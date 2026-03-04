<?php
/**
 * ============================================================================
 * PROFORMA PRINT DATA API
 * ============================================================================
 * Enriches proforma data with operations file details for professional printing
 * ============================================================================
 */

declare(strict_types=1);

require_once __DIR__ . '/../../includes/init.php';
require_once __DIR__ . '/../../includes/role_guard.php';

header('Content-Type: application/json');

// ============================================================================
// AUTHENTICATION
// ============================================================================

if (!isset($_SESSION['auth']['user_id'])) {
    http_response_code(401);
    echo json_encode(['success' => false, 'error' => 'Unauthorized']);
    exit;
}

$invoiceId = (int)($_GET['invoice_id'] ?? 0);

if ($invoiceId <= 0) {
    http_response_code(400);
    echo json_encode(['success' => false, 'error' => 'Invalid invoice ID']);
    exit;
}

$conn = db();

try {
    $printData = getProformaPrintData($conn, $invoiceId);
    echo json_encode([
        'success' => true,
        'data' => $printData
    ]);
} catch (Exception $e) {
    http_response_code(500);
    echo json_encode([
        'success' => false,
        'error' => 'Server error: ' . $e->getMessage()
    ]);
}

// ============================================================================
// MAIN FUNCTION: GET ENRICHED PRINT DATA
// ============================================================================

function getProformaPrintData($conn, $invoiceId) {
    // Step 1: Get Proforma Invoice Header
    $headerSql = "
        SELECT 
            pi.invoice_id,
            pi.invoice_no,
            pi.operations_file_reference,
            pi.linked_quote_ref,
            pi.client_id,
            pi.issue_date,
            pi.due_date,
            pi.currency,
            pi.subtotal_xaf,
            pi.vat_xaf,
            pi.total_xaf,
            pi.advance_percentage,
            pi.payable_amount_xaf,
            pi.bank_details,
            pi.remarks,
            pi.status,
            pi.approval_status,
            pi.created_at,
            
            -- Get client name from quote
            mps.client_name_cached,
            mps.q_bank_details as quote_bank_details,
            mps.q_terms as quote_payment_terms
            
        FROM proforma_invoice pi
        LEFT JOIN marginpricing_simulations mps 
            ON pi.linked_quote_ref = mps.simulation_ref
        WHERE pi.invoice_id = ?
        AND pi.invoice_type = 'PROFORMA'
        LIMIT 1
    ";
    
    $stmt = $conn->prepare($headerSql);
    $stmt->bind_param('i', $invoiceId);
    $stmt->execute();
    $header = $stmt->get_result()->fetch_assoc();
    
    if (!$header) {
        throw new Exception('Proforma invoice not found');
    }
    
    // Step 2: Get Operations File Details (if linked)
    $opsData = null;
    if (!empty($header['operations_file_reference'])) {
        $opsData = getOperationsFileData($conn, $header['operations_file_reference']);
    }
    
    // Step 3: Get Client Master Data (if available)
    $clientData = getClientData($conn, $header['client_id']);
    
    // Step 4: Get Line Items
    $linesSql = "
        SELECT 
            line_id,
            line_no,
            dict_code,
            description,
            qty,
            unit_price_xaf,
            line_total_xaf,
            vat_applicable,
            vat_rate,
            vat_amount_xaf,
            line_total_ttc_xaf,
            remarks,
            is_ad_hoc,
            source_quote_line_id
        FROM proforma_invoice_lines
        WHERE invoice_id = ?
        ORDER BY line_no
    ";
    
    $stmt = $conn->prepare($linesSql);
    $stmt->bind_param('i', $invoiceId);
    $stmt->execute();
    $linesResult = $stmt->get_result();
    
    $lines = [];
    while ($line = $linesResult->fetch_assoc()) {
        $lines[] = [
            'line_no' => (int)$line['line_no'],
            'code' => $line['dict_code'],
            'description' => $line['description'],
            'qty' => (float)$line['qty'],
            'unit_price' => (float)$line['unit_price_xaf'],
            'total_ht' => (float)$line['line_total_xaf'],
            'vat_applicable' => (bool)$line['vat_applicable'],
            'vat_rate' => (float)$line['vat_rate'],
            'vat_amount' => (float)$line['vat_amount_xaf'],
            'total_ttc' => (float)$line['line_total_ttc_xaf'],
            'remarks' => $line['remarks']
        ];
    }
    
    // Step 5: Assemble Complete Print Data
    return [
        // Invoice Header
        'invoice' => [
            'invoice_no' => $header['invoice_no'],
            'issue_date' => $header['issue_date'],
            'due_date' => $header['due_date'],
            'currency' => $header['currency'],
            'status' => $header['status'],
            'linked_quote_ref' => $header['linked_quote_ref'],
            'operations_file_reference' => $header['operations_file_reference']
        ],
        
        // Financial Totals
        'totals' => [
            'subtotal' => (float)$header['subtotal_xaf'],
            'vat' => (float)$header['vat_xaf'],
            'total' => (float)$header['total_xaf'],
            'advance_percentage' => (int)$header['advance_percentage'],
            'payable_advance' => (float)$header['payable_amount_xaf']
        ],
        
        // Client Information
        'client' => [
            'name' => $header['client_name_cached'] ?? $clientData['name'] ?? 'N/A',
            'address' => $clientData['address'] ?? '',
            'niu' => $clientData['niu'] ?? '',
            'attn' => $clientData['contact_person'] ?? '',
            'email' => $clientData['email'] ?? ''
        ],
        
        // Operations/Shipment Details
        'shipment' => $opsData ? [
            'service_type' => formatServiceType($opsData['service_type']),
            'route' => buildRoute($opsData),
            'port_of_loading' => $opsData['port_of_loading'] ?? '-',
            'port_of_delivery' => $opsData['port_of_delivery'] ?? '-',
            'weight' => formatWeight($opsData['gross_weight'], $opsData['weight_unit']),
            'volume' => $opsData['package_count'] ?? '-',
            'commodity' => $opsData['commodity'] ?? '-',
            'commodity_desc' => $opsData['commodity_desc'] ?? '',
            'marks_numbers' => $opsData['marks_numbers'] ?? '-',
            'incoterm' => $opsData['incoterm'] ?? '-',
            'eta' => $opsData['eta'] ?? '',
            'vessel_voyage' => buildVesselVoyage($opsData),
            'bl_awb' => buildBLAWB($opsData)
        ] : null,
        
        // Payment Terms & Bank
        'payment' => [
            'terms' => $header['quote_payment_terms'] ?? '30 Days',
            'bank_details' => $header['bank_details'],
            'remarks' => $header['remarks']
        ],
        
        // Line Items
        'lines' => $lines,
        
        // Metadata
        'meta' => [
            'created_at' => $header['created_at'],
            'generated_at' => date('Y-m-d H:i:s'),
            'generated_by' => $_SESSION['auth']['user_id'] ?? 0
        ]
    ];
}

// ============================================================================
// HELPER: GET OPERATIONS FILE DATA
// ============================================================================

function getOperationsFileData($conn, $fileRef) {
    $sql = "
        SELECT 
            operations_file_reference,
            client_id,
            service_type,
            service_territory,
            voyage_no,
            port_of_loading,
            port_of_delivery,
            commodity,
            commodity_desc,
            gross_weight,
            weight_unit,
            incoterm,
            marks_numbers,
            place_receipt,
            place_delivery,
            eta,
            ata,
            sea_bl,
            sea_vessel,
            sea_voyage,
            sea_pol,
            sea_pod,
            air_mawb,
            air_airline,
            air_flightno,
            air_origin,
            air_dest,
            inland_truck,
            inland_decl,
            package_count,
            operations_status
        FROM operations_file_master
        WHERE operations_file_reference = ?
        LIMIT 1
    ";
    
    $stmt = $conn->prepare($sql);
    $stmt->bind_param('s', $fileRef);
    $stmt->execute();
    $result = $stmt->get_result();
    
    return $result->fetch_assoc();
}

// ============================================================================
// HELPER: GET CLIENT DATA
// ============================================================================

function getClientData($conn, $clientId) {
    if (empty($clientId) || $clientId === 'GENERIC') {
        return null;
    }
    
    $sql = "
        SELECT 
            client_code,
            client_name,
            address_line1,
            address_line2,
            city,
            country,
            niu_tax_id,
            contact_person,
            email,
            phone
        FROM client_master
        WHERE client_code = ?
        LIMIT 1
    ";
    
    $stmt = $conn->prepare($sql);
    $stmt->bind_param('s', $clientId);
    $stmt->execute();
    $result = $stmt->get_result();
    $client = $result->fetch_assoc();
    
    if (!$client) {
        return null;
    }
    
    return [
        'name' => $client['client_name'],
        'address' => trim(implode(', ', array_filter([
            $client['address_line1'],
            $client['address_line2'],
            $client['city'],
            $client['country']
        ]))),
        'niu' => $client['niu_tax_id'] ?? '',
        'contact_person' => $client['contact_person'] ?? '',
        'email' => $client['email'] ?? '',
        'phone' => $client['phone'] ?? ''
    ];
}

// ============================================================================
// FORMATTING UTILITIES
// ============================================================================

function formatServiceType($serviceType) {
    $map = [
        'SEA_FREIGHT_IMPORT' => 'Sea Freight Import',
        'SEA_FREIGHT_EXPORT' => 'Sea Freight Export',
        'AIR_FREIGHT_IMPORT' => 'Air Freight Import',
        'AIR_FREIGHT_EXPORT' => 'Air Freight Export',
        'INLAND_TRANSPORT' => 'Inland Transport',
        'WAREHOUSE' => 'Warehousing',
        'CUSTOMS_CLEARANCE' => 'Customs Clearance'
    ];
    
    return $map[$serviceType] ?? $serviceType;
}

function buildRoute($ops) {
    if ($ops['service_type'] === 'SEA_FREIGHT_IMPORT' || $ops['service_type'] === 'SEA_FREIGHT_EXPORT') {
        $pol = $ops['sea_pol'] ?? $ops['port_of_loading'] ?? '';
        $pod = $ops['sea_pod'] ?? $ops['port_of_delivery'] ?? '';
        return trim("$pol → $pod");
    }
    
    if ($ops['service_type'] === 'AIR_FREIGHT_IMPORT' || $ops['service_type'] === 'AIR_FREIGHT_EXPORT') {
        $origin = $ops['air_origin'] ?? '';
        $dest = $ops['air_dest'] ?? '';
        return trim("$origin → $dest");
    }
    
    return '-';
}

function formatWeight($weight, $unit) {
    if (empty($weight)) {
        return '-';
    }
    
    $formattedWeight = number_format((float)$weight, 2);
    $unit = strtoupper($unit ?? 'KG');
    
    return "$formattedWeight $unit";
}

function buildVesselVoyage($ops) {
    if (!empty($ops['sea_vessel']) && !empty($ops['sea_voyage'])) {
        return $ops['sea_vessel'] . ' / ' . $ops['sea_voyage'];
    }
    
    if (!empty($ops['air_airline']) && !empty($ops['air_flightno'])) {
        return $ops['air_airline'] . ' ' . $ops['air_flightno'];
    }
    
    return '-';
}

function buildBLAWB($ops) {
    if (!empty($ops['sea_bl'])) {
        return 'B/L: ' . $ops['sea_bl'];
    }
    
    if (!empty($ops['air_mawb'])) {
        return 'MAWB: ' . $ops['air_mawb'];
    }
    
    return '-';
}