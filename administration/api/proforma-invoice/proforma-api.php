<?php
/**
 * ============================================================================
 * SMART LS - PROFORMA INVOICE API v5.0 (FINAL - Smart Receivables Integration)
 * ============================================================================
 * NEW RULES:
 * 1. Smart Receivables reads ONLY ISSUED_LOCKED PRIs (not PAID)
 * 2. PRI payments are FULL payment only (no partial)
 * 3. Once PAID → update OFM aggregates and remove from Smart Receivables
 * 4. Block new PRI creation if previous PRI is ISSUED_LOCKED (unpaid)
 * 5. OFM aggregates ALL paid PRI amounts (cumulative)
 * ============================================================================
 */

declare(strict_types=1);

require_once __DIR__ . '/../../includes/init.php';
require_once __DIR__ . '/../../includes/role_guard.php';

header('Content-Type: application/json');

// ============================================================================
// AUTHENTICATION & ROLE CHECK
// ============================================================================

if (!isset($_SESSION['auth']['user_id'])) {
    http_response_code(401);
    echo json_encode(['success' => false, 'error' => 'Unauthorized']);
    exit;
}

$userId = (int)$_SESSION['auth']['user_id'];
$userRole = strtoupper($_SESSION['auth']['role'] ?? 'GUEST');
$action = $_GET['action'] ?? $_POST['action'] ?? '';

$conn = db();

// ============================================================================
// ROUTING
// ============================================================================

try {
    switch ($action) {
        case 'get_clients':
            echo json_encode(['success' => true, 'clients' => []]);
            break;
            
        case 'get_quotations_dropdown':
            getQuotationsDropdown($conn);
            break;
            
        case 'get_quotation_prefill':
            $quoteRef = $_GET['quote_ref'] ?? null;
            getQuotationPrefill($conn, $quoteRef);
            break;
            
        case 'search_dictionary':
            $query = $_GET['q'] ?? '';
            searchDictionary($conn, $query);
            break;
            
        case 'save_proforma':
            $input = json_decode(file_get_contents('php://input'), true);
            saveProforma($conn, $input, $userId, $userRole);
            break;
            
        case 'get_all_proformas':
            getAllProformas($conn);
            break;
            
        case 'get_proforma_detail':
            $invoiceId = (int)($_GET['invoice_id'] ?? 0);
            getProformaDetail($conn, $invoiceId);
            break;
            
        case 'get_kpis':
            getKPIs($conn);
            break;
            
        case 'submit_for_approval':
            $input = json_decode(file_get_contents('php://input'), true);
            submitForApproval($conn, $input['invoice_id'], $userId);
            break;
            
        case 'approve_proforma':
            $input = json_decode(file_get_contents('php://input'), true);
            approveProforma($conn, $input['invoice_id'], $userId, $userRole);
            break;
            
        case 'reject_proforma':
            $input = json_decode(file_get_contents('php://input'), true);
            rejectProforma($conn, $input['invoice_id'], $userId, $userRole, $input['reason'] ?? '');
            break;
            
        case 'issue_proforma':
            $input = json_decode(file_get_contents('php://input'), true);
            issueProforma($conn, $input['invoice_id'], $userId);
            break;
            
        case 'cancel_proforma':
            $input = json_decode(file_get_contents('php://input'), true);
            cancelProforma($conn, $input['invoice_id'], $userId, $userRole);
            break;
            
        // ========================================================================
        // MODIFIED: PAYMENT TRACKING FOR SMART RECEIVABLES INTEGRATION
        // ========================================================================
        
        case 'record_payment':
            $input = json_decode(file_get_contents('php://input'), true);
            recordAdvancePayment($conn, $input, $userId, $userRole);
            break;
            
        case 'get_payment_history':
            $invoiceId = (int)($_GET['invoice_id'] ?? 0);
            getPaymentHistory($conn, $invoiceId);
            break;
            
        case 'get_payment_summary':
            $invoiceId = (int)($_GET['invoice_id'] ?? 0);
            getPaymentSummary($conn, $invoiceId);
            break;
            
        case 'void_payment':
            $input = json_decode(file_get_contents('php://input'), true);
            voidPayment($conn, $input['payment_id'], $userId, $userRole);
            break;
            
        default:
            http_response_code(400);
            echo json_encode(['success' => false, 'error' => 'Invalid action']);
    }
    
} catch (Exception $e) {
    http_response_code(500);
    echo json_encode([
        'success' => false, 
        'error' => 'Server error: ' . $e->getMessage()
    ]);
}

// ============================================================================
// MODIFIED: GET QUOTATIONS FOR DROPDOWN
// ============================================================================

function getQuotationsDropdown($conn) {
    /**
     * NEW BLOCKING RULE:
     * - Block if ANY ISSUED_LOCKED PRI exists (awaiting payment)
     * - Allow only after previous PRI is PAID
     */
    
    $sql = "
        SELECT 
            mps.id,
            mps.simulation_ref,
            mps.client_name_cached,
            mps.operations_file_reference,
            mps.q_bank_details,
            mps.q_terms,
            mps.status,
            mps.total_sell_ttc,
            mps.created_at,
            
            -- Check if there's an ISSUED_LOCKED proforma (awaiting payment)
            (SELECT COUNT(*) 
             FROM proforma_invoice pi 
             WHERE pi.linked_quote_ref = mps.simulation_ref 
             AND pi.invoice_type = 'PROFORMA'
             AND pi.status = 'ISSUED_LOCKED'
            ) as has_issued_unpaid,
            
            -- Get info about existing proformas
            (SELECT GROUP_CONCAT(
                CONCAT(invoice_no, ' (', status, 
                       CASE 
                           WHEN status = 'PAID' THEN ' - Paid'
                           WHEN status = 'ISSUED_LOCKED' THEN ' - Awaiting Payment'
                           ELSE ''
                       END,
                       ')')
                SEPARATOR ', '
             )
             FROM proforma_invoice pi 
             WHERE pi.linked_quote_ref = mps.simulation_ref 
             AND pi.invoice_type = 'PROFORMA'
             AND pi.status != 'CANCELLED'
            ) as existing_proformas
            
        FROM marginpricing_simulations mps
        WHERE mps.status IN ('APPROVED', 'QUOTED')
        ORDER BY mps.created_at DESC
        LIMIT 100
    ";
    
    $result = $conn->query($sql);
    $quotations = [];
    
    while ($row = $result->fetch_assoc()) {
        $hasIssuedUnpaid = (int)$row['has_issued_unpaid'] > 0;
        
        $quotations[] = [
            'id' => (int)$row['id'],
            'simulation_ref' => $row['simulation_ref'],
            'client_name' => $row['client_name_cached'],
            'file_reference' => $row['operations_file_reference'],
            'bank_details' => $row['q_bank_details'],
            'payment_terms' => $row['q_terms'],
            'total_ttc' => (float)$row['total_sell_ttc'],
            'has_unpaid_draft' => $hasIssuedUnpaid,
            'existing_proformas' => $row['existing_proformas'],
            'is_blocked' => $hasIssuedUnpaid,
            'display_text' => $row['simulation_ref'] . ' - ' . $row['client_name_cached'] . 
                             ($hasIssuedUnpaid ? ' ⚠️ Payment pending' : ''),
            'warning_message' => $hasIssuedUnpaid 
                ? 'This quotation has an issued proforma awaiting payment. Please complete payment before creating a new advance request.'
                : null
        ];
    }
    
    echo json_encode([
        'success' => true, 
        'quotations' => $quotations
    ]);
}

// ============================================================================
// GET QUOTATION PREFILL DATA (UNCHANGED)
// ============================================================================

function getQuotationPrefill($conn, $quoteRef) {
    if (!$quoteRef) {
        http_response_code(400);
        echo json_encode(['success' => false, 'error' => 'Quote reference required']);
        return;
    }
    
    // Get header data
    $headerSql = "
        SELECT 
            id,
            simulation_ref,
            client_name_cached,
            operations_file_reference,
            q_bank_details,
            q_terms,
            currency,
            total_sell_ht,
            total_sell_vat,
            total_sell_ttc
        FROM marginpricing_simulations
        WHERE simulation_ref = ?
        LIMIT 1
    ";
    
    $stmt = $conn->prepare($headerSql);
    $stmt->bind_param('s', $quoteRef);
    $stmt->execute();
    $header = $stmt->get_result()->fetch_assoc();
    
    if (!$header) {
        http_response_code(404);
        echo json_encode(['success' => false, 'error' => 'Quotation not found']);
        return;
    }
    
    // Get line items
    $linesSql = "
        SELECT 
            id,
            line_no,
            item_code,
            item_description,
            qty,
            sell_unit,
            sell_total_ht,
            vat_applicable,
            vat_rate,
            sell_total_vat,
            sell_total_ttc,
            quote_remarks,
            print_on_quote
        FROM marginpricing_simulation_lines
        WHERE simulation_ref = ?
        AND print_on_quote = 1
        ORDER BY line_no
    ";
    
    $stmt = $conn->prepare($linesSql);
    $stmt->bind_param('s', $quoteRef);
    $stmt->execute();
    $linesResult = $stmt->get_result();
    
    $lines = [];
    while ($line = $linesResult->fetch_assoc()) {
        $lines[] = [
            'line_id' => (int)$line['id'],
            'line_no' => (int)$line['line_no'],
            'code' => $line['item_code'],
            'description' => $line['item_description'],
            'qty' => (float)$line['qty'],
            'unit_price' => (float)$line['sell_unit'],
            'unit' => (float)$line['sell_unit'],
            'total_ht' => (float)$line['sell_total_ht'],
            'vat_applicable' => (int)$line['vat_applicable'] === 1,
            'vat' => (int)$line['vat_applicable'] === 1,
            'vat_rate' => (float)$line['vat_rate'],
            'vat_amount' => (float)$line['sell_total_vat'],
            'total_ttc' => (float)$line['sell_total_ttc'],
            'remarks' => $line['quote_remarks'],
            'is_ad_hoc' => false,
            'source_quote_line_id' => (int)$line['id']
        ];
    }
    
    echo json_encode([
        'success' => true,
        'prefill' => [
            'simulation_id' => (int)$header['id'],
            'simulation_ref' => $header['simulation_ref'],
            'client_name' => $header['client_name_cached'],
            'file_reference' => $header['operations_file_reference'],
            'bank_details' => $header['q_bank_details'],
            'payment_terms' => $header['q_terms'],
            'currency' => $header['currency'],
            'total_ht' => (float)$header['total_sell_ht'],
            'total_vat' => (float)$header['total_sell_vat'],
            'total_ttc' => (float)$header['total_sell_ttc'],
            'lines' => $lines
        ]
    ]);
}

// ============================================================================
// SEARCH FINANCIAL DICTIONARY (UNCHANGED)
// ============================================================================

function searchDictionary($conn, $query) {
    if (strlen($query) < 1) {
        echo json_encode(['success' => true, 'items' => []]);
        return;
    }
    
    $sql = "
        SELECT 
            code,
            name_en,
            name_fr,
            category,
            vat_treatment,
            is_billable
        FROM financial_dictionary
        WHERE status = 'ACTIVE'
        AND is_billable = 1
        AND (
            code LIKE ? 
            OR name_en LIKE ?
            OR name_fr LIKE ?
        )
        ORDER BY 
            CASE 
                WHEN code LIKE ? THEN 1
                WHEN name_en LIKE ? THEN 2
                ELSE 3
            END,
            code
        LIMIT 20
    ";
    
    $stmt = $conn->prepare($sql);
    $searchTerm = '%' . $query . '%';
    $priorityTerm = $query . '%';
    
    $stmt->bind_param('sssss', 
        $searchTerm, $searchTerm, $searchTerm,
        $priorityTerm, $priorityTerm
    );
    
    $stmt->execute();
    $result = $stmt->get_result();
    
    $items = [];
    while ($row = $result->fetch_assoc()) {
        $items[] = [
            'code' => $row['code'],
            'description' => $row['name_en'],
            'description_fr' => $row['name_fr'],
            'category' => $row['category'],
            'vat_applicable' => ($row['vat_treatment'] === 'VAT_APPLICABLE_STANDARD')
        ];
    }
    
    echo json_encode(['success' => true, 'items' => $items]);
}

// ============================================================================
// SAVE PROFORMA (UNCHANGED - validation handled in dropdown)
// ============================================================================

function saveProforma($conn, $input, $userId, $userRole) {
    if (!isset($input['invoice_id']) && $userRole !== 'FINANCE' && $userRole !== 'ADMIN') {
        http_response_code(403);
        echo json_encode(['success' => false, 'error' => 'Only Finance can create proformas']);
        return;
    }
    
    // Check if locked (for edits)
    if (isset($input['invoice_id']) && $input['invoice_id'] > 0) {
        $checkSql = "SELECT status, approval_status FROM proforma_invoice WHERE invoice_id = ?";
        $stmt = $conn->prepare($checkSql);
        $invoiceId = (int)$input['invoice_id'];
        $stmt->bind_param('i', $invoiceId);
        $stmt->execute();
        $result = $stmt->get_result();
        
        if ($result->num_rows > 0) {
            $current = $result->fetch_assoc();
            if ($current['status'] === 'ISSUED_LOCKED' || $current['status'] === 'PAID' || $current['approval_status'] === 'APPROVED') {
                http_response_code(403);
                echo json_encode(['success' => false, 'error' => 'Cannot edit locked/approved/paid proforma']);
                return;
            }
        }
    }
    
    // Calculate totals
    $totals = calculateTotals($input['lines'], $input['advance_percentage'] ?? 100);
    
    $conn->begin_transaction();
    
    try {
        if (isset($input['invoice_id']) && $input['invoice_id'] > 0) {
            $invoiceId = updateProformaHeader($conn, $input, $totals, $userId);
        } else {
            $invoiceId = createProformaHeader($conn, $input, $totals, $userId);
        }
        
        saveProformaLines($conn, $invoiceId, $input['lines']);
        
        $conn->commit();
        
        echo json_encode([
            'success' => true,
            'invoice_id' => $invoiceId,
            'message' => 'Proforma saved successfully'
        ]);
        
    } catch (Exception $e) {
        $conn->rollback();
        throw $e;
    }
}

// ============================================================================
// HELPER: CALCULATE TOTALS (UNCHANGED)
// ============================================================================

function calculateTotals($lines, $advancePercentage) {
    $subtotal = 0;
    $totalVat = 0;
    
    foreach ($lines as $line) {
        $qty = (float)$line['qty'];
        $unitPrice = (float)$line['unit_price'];
        $lineHT = $qty * $unitPrice;
        
        $subtotal += $lineHT;
        
        if ($line['vat_applicable']) {
            $vatRate = $line['vat_rate'] ?? 0.1925;
            $totalVat += ($lineHT * $vatRate);
        }
    }
    
    $grandTotal = $subtotal + $totalVat;
    $advancePct = max(1, min(100, (int)$advancePercentage));
    $payableAdvance = ($grandTotal * $advancePct) / 100;
    
    return [
        'subtotal_xaf' => round($subtotal, 2),
        'vat_xaf' => round($totalVat, 2),
        'total_xaf' => round($grandTotal, 2),
        'advance_percentage' => $advancePct,
        'payable_amount_xaf' => round($payableAdvance, 2)
    ];
}

// ============================================================================
// HELPER: CREATE PROFORMA HEADER (UNCHANGED)
// ============================================================================

function createProformaHeader($conn, $input, $totals, $userId) {
    $invoiceNo = generateProformaNumber($conn);
    
    $sql = "
        INSERT INTO proforma_invoice (
            invoice_no,
            invoice_type,
            operations_file_reference,
            linked_quote_ref,
            client_id,
            issue_date,
            due_date,
            currency,
            subtotal_xaf,
            vat_xaf,
            total_xaf,
            advance_percentage,
            payable_amount_xaf,
            total_percentage_paid,
            total_amount_paid_xaf,
            remaining_percentage,
            remaining_amount_xaf,
            payment_count,
            bank_details,
            remarks,
            status,
            approval_status,
            created_by_user_id,
            created_at
        ) VALUES (
            ?, 'PROFORMA', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 
            0, 0, 100, ?, 0,
            ?, ?, 'DRAFT', NULL, ?, NOW()
        )
    ";
    
    $stmt = $conn->prepare($sql);
    
    $dueDate = date('Y-m-d', strtotime($input['issue_date'] . ' +30 days'));
    $clientId = $input['client_id'] ?? 'GENERIC';
    
    $fileRef = $input['file_reference'] ?? '';
    $linkedQuoteRef = $input['linked_quote_ref'] ?? '';
    $issueDate = $input['issue_date'];
    $currency = $input['currency'];
    $remainingAmount = $totals['total_xaf'];
    
    $bankDetails = !empty($input['bank_details']) 
        ? $input['bank_details'] 
        : "Bank: AFRILAND FIRST BANK\nAccount Name: SMART LOGISTICS AND SERVICES LTD\nAccount Number: 10005-0006-107018411001-93\nSwift Code: CCEICRBA\nIBAN: CM21-1000-5000-6107-0184-1100-1-93";
    
    $remarks = $input['remarks'] ?? '';
    
    $stmt->bind_param('sssssssdddiddssi',
        $invoiceNo,
        $fileRef,
        $linkedQuoteRef,
        $clientId,
        $issueDate,
        $dueDate,
        $currency,
        $totals['subtotal_xaf'],
        $totals['vat_xaf'],
        $totals['total_xaf'],
        $totals['advance_percentage'],
        $totals['payable_amount_xaf'],
        $remainingAmount,
        $bankDetails,
        $remarks,
        $userId
    );
    
    $stmt->execute();
    return $conn->insert_id;
}

// ============================================================================
// HELPER: UPDATE PROFORMA HEADER (UNCHANGED)
// ============================================================================

function updateProformaHeader($conn, $input, $totals, $userId) {
    $sql = "
        UPDATE proforma_invoice SET
            operations_file_reference = ?,
            linked_quote_ref = ?,
            issue_date = ?,
            currency = ?,
            subtotal_xaf = ?,
            vat_xaf = ?,
            total_xaf = ?,
            advance_percentage = ?,
            payable_amount_xaf = ?,
            bank_details = ?,
            remarks = ?
        WHERE invoice_id = ?
        AND status = 'DRAFT'
    ";
    
    $stmt = $conn->prepare($sql);
    
    $fileRef = $input['file_reference'] ?? '';
    $linkedQuoteRef = $input['linked_quote_ref'] ?? '';
    $issueDate = $input['issue_date'];
    $currency = $input['currency'];
    
    $bankDetails = !empty($input['bank_details']) 
        ? $input['bank_details'] 
        : "Bank: AFRILAND FIRST BANK\nAccount Name: SMART LOGISTICS AND SERVICES LTD\nAccount Number: 10005-0006-107018411001-93\nSwift Code: CCEICRBA\nIBAN: CM21-1000-5000-6107-0184-1100-1-93";
    
    $remarks = $input['remarks'] ?? '';
    $invoiceId = (int)$input['invoice_id'];
    
    $stmt->bind_param('ssssdddidssi',
        $fileRef,
        $linkedQuoteRef,
        $issueDate,
        $currency,
        $totals['subtotal_xaf'],
        $totals['vat_xaf'],
        $totals['total_xaf'],
        $totals['advance_percentage'],
        $totals['payable_amount_xaf'],
        $bankDetails,
        $remarks,
        $invoiceId
    );
    
    $stmt->execute();
    return (int)$input['invoice_id'];
}

// ============================================================================
// HELPER: SAVE PROFORMA LINES (UNCHANGED)
// ============================================================================

function saveProformaLines($conn, $invoiceId, $lines) {
    $deleteSql = "DELETE FROM proforma_invoice_lines WHERE invoice_id = ?";
    $stmt = $conn->prepare($deleteSql);
    $stmt->bind_param('i', $invoiceId);
    $stmt->execute();
    
    $insertSql = "
        INSERT INTO proforma_invoice_lines (
            invoice_id,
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
            source_quote_line_id,
            created_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NOW())
    ";
    
    $stmt = $conn->prepare($insertSql);
    
    foreach ($lines as $idx => $line) {
        $lineNo = $idx + 1;
        $qty = (float)$line['qty'];
        $unitPrice = (float)$line['unit_price'];
        $lineHT = $qty * $unitPrice;
        
        $vatApplicable = (int)($line['vat_applicable'] ?? false);
        $vatRate = $vatApplicable ? (float)($line['vat_rate'] ?? 0.1925) : 0;
        $vatAmount = $lineHT * $vatRate;
        $lineTTC = $lineHT + $vatAmount;
        
        $isAdHoc = (int)($line['is_ad_hoc'] ?? false);
        
        $code = $line['code'] ?? '';
        $description = $line['description'] ?? '';
        $remarks = $line['remarks'] ?? '';
        
        $sourceLineId = isset($line['source_quote_line_id']) && $line['source_quote_line_id'] !== null 
            ? (int)$line['source_quote_line_id'] 
            : 0;
        
        $stmt->bind_param('iissdddidddsii',
            $invoiceId,
            $lineNo,
            $code,
            $description,
            $qty,
            $unitPrice,
            $lineHT,
            $vatApplicable,
            $vatRate,
            $vatAmount,
            $lineTTC,
            $remarks,
            $isAdHoc,
            $sourceLineId
        );
        
        $stmt->execute();
    }
}

// ============================================================================
// GET ALL PROFORMAS FOR DASHBOARD (UNCHANGED)
// ============================================================================

function getAllProformas($conn) {
    $sql = "
        SELECT 
            pi.invoice_id,
            pi.invoice_no,
            pi.operations_file_reference,
            pi.linked_quote_ref,
            pi.client_id,
            pi.issue_date,
            pi.currency,
            pi.subtotal_xaf,
            pi.vat_xaf,
            pi.total_xaf,
            pi.advance_percentage,
            pi.payable_amount_xaf,
            pi.total_percentage_paid,
            pi.total_amount_paid_xaf,
            pi.remaining_percentage,
            pi.remaining_amount_xaf,
            pi.payment_count,
            pi.status,
            pi.approval_status,
            pi.created_at,
            
            mps.client_name_cached,
            mps.total_sell_ttc as quote_total
            
        FROM proforma_invoice pi
        LEFT JOIN marginpricing_simulations mps 
            ON pi.linked_quote_ref = mps.simulation_ref
        WHERE pi.invoice_type = 'PROFORMA'
        ORDER BY pi.created_at DESC
        LIMIT 200
    ";
    
    $result = $conn->query($sql);
    $proformas = [];
    
    while ($row = $result->fetch_assoc()) {
        $workflowStatus = determineWorkflowStatus(
            $row['status'], 
            $row['approval_status']
        );
        
        $paymentStatus = determinePaymentStatus(
            (float)$row['total_percentage_paid'],
            (int)$row['payment_count']
        );
        
        $proformas[] = [
            'invoice_id' => (int)$row['invoice_id'],
            'invoice_no' => $row['invoice_no'],
            'file_reference' => $row['operations_file_reference'],
            'linked_quote_ref' => $row['linked_quote_ref'],
            'client_name' => $row['client_name_cached'] ?? 'N/A',
            'issue_date' => date('Y-m-d', strtotime($row['issue_date'])),
            'currency' => $row['currency'],
            'subtotal' => (float)$row['subtotal_xaf'],
            'vat' => (float)$row['vat_xaf'],
            'total' => (float)$row['total_xaf'],
            'advance_percentage' => (int)$row['advance_percentage'],
            'payable_advance' => (float)$row['payable_amount_xaf'],
            'total_paid_percentage' => (float)$row['total_percentage_paid'],
            'total_paid_amount' => (float)$row['total_amount_paid_xaf'],
            'remaining_percentage' => (float)$row['remaining_percentage'],
            'remaining_amount' => (float)$row['remaining_amount_xaf'],
            'payment_count' => (int)$row['payment_count'],
            'quote_total' => (float)($row['quote_total'] ?? 0),
            'status' => $row['status'],
            'approval_status' => $row['approval_status'],
            'workflow_status' => $workflowStatus,
            'payment_status' => $paymentStatus,
            'created_at' => $row['created_at']
        ];
    }
    
    echo json_encode([
        'success' => true,
        'proformas' => $proformas
    ]);
}

// ============================================================================
// GET PROFORMA DETAIL (UNCHANGED)
// ============================================================================

function getProformaDetail($conn, $invoiceId) {
    if ($invoiceId <= 0) {
        http_response_code(400);
        echo json_encode(['success' => false, 'error' => 'Invalid invoice ID']);
        return;
    }
    
    $headerSql = "
        SELECT 
            pi.*,
            mps.client_name_cached,
            mps.operations_file_reference as quote_file_ref
        FROM proforma_invoice pi
        LEFT JOIN marginpricing_simulations mps 
            ON pi.linked_quote_ref = mps.simulation_ref
        WHERE pi.invoice_id = ?
        AND pi.invoice_type = 'PROFORMA'
    ";
    
    $stmt = $conn->prepare($headerSql);
    $stmt->bind_param('i', $invoiceId);
    $stmt->execute();
    $header = $stmt->get_result()->fetch_assoc();
    
    if (!$header) {
        http_response_code(404);
        echo json_encode(['success' => false, 'error' => 'Proforma not found']);
        return;
    }
    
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
            'line_id' => (int)$line['line_id'],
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
            'remarks' => $line['remarks'],
            'is_ad_hoc' => (bool)$line['is_ad_hoc'],
            'source_quote_line_id' => $line['source_quote_line_id']
        ];
    }
    
    $workflowStatus = determineWorkflowStatus(
        $header['status'], 
        $header['approval_status']
    );
    
    $paymentStatus = determinePaymentStatus(
        (float)$header['total_percentage_paid'],
        (int)$header['payment_count']
    );
    
    echo json_encode([
        'success' => true,
        'proforma' => [
            'invoice_id' => (int)$header['invoice_id'],
            'invoice_no' => $header['invoice_no'],
            'file_reference' => $header['operations_file_reference'],
            'linked_quote_ref' => $header['linked_quote_ref'],
            'client_name' => $header['client_name_cached'] ?? 'N/A',
            'issue_date' => date('Y-m-d', strtotime($header['issue_date'])),
            'due_date' => $header['due_date'],
            'currency' => $header['currency'],
            'subtotal' => (float)$header['subtotal_xaf'],
            'vat' => (float)$header['vat_xaf'],
            'total' => (float)$header['total_xaf'],
            'advance_percentage' => (int)$header['advance_percentage'],
            'payable_advance' => (float)$header['payable_amount_xaf'],
            'total_paid_percentage' => (float)$header['total_percentage_paid'],
            'total_paid_amount' => (float)$header['total_amount_paid_xaf'],
            'remaining_percentage' => (float)$header['remaining_percentage'],
            'remaining_amount' => (float)$header['remaining_amount_xaf'],
            'payment_count' => (int)$header['payment_count'],
            'bank_details' => $header['bank_details'],
            'remarks' => $header['remarks'],
            'status' => $header['status'],
            'approval_status' => $header['approval_status'],
            'workflow_status' => $workflowStatus,
            'payment_status' => $paymentStatus,
            'lines' => $lines
        ]
    ]);
}

// ============================================================================
// MODIFIED: GET KPIs
// ============================================================================

function getKPIs($conn) {
    $month = date('m');
    $year = date('Y');

    // Total unique quotes with proformas
    $proformaValueSql = "
        SELECT 
            COUNT(DISTINCT linked_quote_ref) as total_unique_quotes_mtd,
            COALESCE(SUM(unique_val), 0) as total_proformas_value_mtd
        FROM (
            SELECT linked_quote_ref, MAX(total_xaf) as unique_val 
            FROM proforma_invoice 
            WHERE invoice_type = 'PROFORMA'
            AND MONTH(created_at) = ? AND YEAR(created_at) = ?
            GROUP BY linked_quote_ref
        ) as sub
    ";
    $stmt = $conn->prepare($proformaValueSql);
    $stmt->bind_param('ii', $month, $year);
    $stmt->execute();
    $proformaValueData = $stmt->get_result()->fetch_assoc();
    
    // Total issued (ISSUED_LOCKED status)
    $issuedSql = "
        SELECT 
            COUNT(*) as total_issued_mtd,
            COALESCE(SUM(payable_amount_xaf), 0) as total_issued_amount_mtd
        FROM proforma_invoice
        WHERE invoice_type = 'PROFORMA'
        AND status IN ('ISSUED_LOCKED', 'PAID')
        AND MONTH(issue_date) = ? AND YEAR(issue_date) = ?
    ";
    $stmt = $conn->prepare($issuedSql);
    $stmt->bind_param('ii', $month, $year);
    $stmt->execute();
    $issuedData = $stmt->get_result()->fetch_assoc();

    // Pending payments (ISSUED_LOCKED only - awaiting payment)
    $pendingSql = "
        SELECT COUNT(*) as pending_count
        FROM proforma_invoice
        WHERE invoice_type = 'PROFORMA'
        AND status = 'ISSUED_LOCKED'
    ";
    $pendingResult = $conn->query($pendingSql);
    $pendingData = $pendingResult->fetch_assoc();
    
    // Total collected (from payment history)
    $collectedSql = "
        SELECT 
            COALESCE(SUM(amount_paid_xaf), 0) as total_collected_mtd,
            COUNT(*) as total_payments_mtd
        FROM proforma_payment_history
        WHERE MONTH(payment_date) = ? AND YEAR(payment_date) = ?
    ";
    $stmt = $conn->prepare($collectedSql);
    $stmt->bind_param('ii', $month, $year);
    $stmt->execute();
    $collectedData = $stmt->get_result()->fetch_assoc();
    
    $totalProformasValue = (float)$proformaValueData['total_proformas_value_mtd'];
    $totalIssuedAmount = (float)$issuedData['total_issued_amount_mtd'];
    $totalCollected = (float)($collectedData['total_collected_mtd'] ?? 0);

    $conversionRate = $totalProformasValue > 0 ? round(($totalIssuedAmount / $totalProformasValue) * 100, 1) : 0;
    $collectionRate = $totalIssuedAmount > 0 ? round(($totalCollected / $totalIssuedAmount) * 100, 1) : 0;
    
    echo json_encode([
        'success' => true,
        'kpis' => [
            'total_proformas_mtd' => (int)$proformaValueData['total_unique_quotes_mtd'],
            'total_proformas_value' => $totalProformasValue,
            'total_issued_mtd' => (int)$issuedData['total_issued_mtd'],
            'total_issued_amount' => $totalIssuedAmount,
            'conversion_rate' => $conversionRate,
            'pending_payments' => (int)$pendingData['pending_count'],
            'total_collected_mtd' => $totalCollected,
            'total_payments_mtd' => (int)($collectedData['total_payments_mtd'] ?? 0),
            'collection_rate' => $collectionRate
        ]
    ]);
}

// ============================================================================
// WORKFLOW FUNCTIONS (UNCHANGED)
// ============================================================================

function submitForApproval($conn, $invoiceId, $userId) {
    $sql = "
        UPDATE proforma_invoice 
        SET approval_status = 'PENDING'
        WHERE invoice_id = ?
        AND status = 'DRAFT'
        AND (approval_status IS NULL OR approval_status = 'REJECTED')
    ";
    
    $stmt = $conn->prepare($sql);
    $stmt->bind_param('i', $invoiceId);
    $stmt->execute();
    
    if ($stmt->affected_rows > 0) {
        echo json_encode([
            'success' => true, 
            'message' => 'Submitted for approval'
        ]);
    } else {
        echo json_encode([
            'success' => false, 
            'error' => 'Failed to submit or already submitted'
        ]);
    }
}

function approveProforma($conn, $invoiceId, $userId, $userRole) {
    if ($userRole !== 'MANAGEMENT' && $userRole !== 'ADMIN') {
        http_response_code(403);
        echo json_encode(['success' => false, 'error' => 'Only Management can approve']);
        return;
    }
    
    $sql = "
        UPDATE proforma_invoice 
        SET 
            approval_status = 'APPROVED',
            approved_by_user_id = ?,
            approved_at = NOW()
        WHERE invoice_id = ?
        AND approval_status = 'PENDING'
    ";
    
    $stmt = $conn->prepare($sql);
    $stmt->bind_param('ii', $userId, $invoiceId);
    $stmt->execute();
    
    if ($stmt->affected_rows > 0) {
        echo json_encode([
            'success' => true, 
            'message' => 'Proforma approved successfully'
        ]);
    } else {
        echo json_encode([
            'success' => false, 
            'error' => 'Failed to approve or not pending'
        ]);
    }
}

function rejectProforma($conn, $invoiceId, $userId, $userRole, $reason) {
    if ($userRole !== 'MANAGEMENT' && $userRole !== 'ADMIN') {
        http_response_code(403);
        echo json_encode(['success' => false, 'error' => 'Only Management can reject']);
        return;
    }
    
    $sql = "
        UPDATE proforma_invoice 
        SET 
            approval_status = 'REJECTED',
            remarks = CONCAT(COALESCE(remarks, ''), '\n[REJECTED by ', ?, ': ', ?, ']')
        WHERE invoice_id = ?
        AND approval_status = 'PENDING'
    ";
    
    $stmt = $conn->prepare($sql);
    $stmt->bind_param('ssi', $userRole, $reason, $invoiceId);
    $stmt->execute();
    
    if ($stmt->affected_rows > 0) {
        echo json_encode([
            'success' => true, 
            'message' => 'Proforma rejected'
        ]);
    } else {
        echo json_encode([
            'success' => false, 
            'error' => 'Failed to reject or not pending'
        ]);
    }
}

function issueProforma($conn, $invoiceId, $userId) {
    $sql = "
        UPDATE proforma_invoice 
        SET status = 'ISSUED_LOCKED'
        WHERE invoice_id = ?
        AND approval_status = 'APPROVED'
        AND status = 'DRAFT'
    ";
    
    $stmt = $conn->prepare($sql);
    $stmt->bind_param('i', $invoiceId);
    $stmt->execute();
    
    if ($stmt->affected_rows > 0) {
        echo json_encode([
            'success' => true, 
            'message' => 'Proforma issued and locked successfully'
        ]);
    } else {
        echo json_encode([
            'success' => false, 
            'error' => 'Cannot issue - not approved or already issued'
        ]);
    }
}

function cancelProforma($conn, $invoiceId, $userId, $userRole) {
    if ($userRole !== 'FINANCE' && $userRole !== 'ADMIN') {
        http_response_code(403);
        echo json_encode(['success' => false, 'error' => 'Only Finance/Admin can cancel proformas']);
        return;
    }
    
    $checkSql = "
        SELECT 
            invoice_no,
            status,
            approval_status,
            total_percentage_paid,
            payment_count
        FROM proforma_invoice
        WHERE invoice_id = ?
        AND invoice_type = 'PROFORMA'
    ";
    
    $stmt = $conn->prepare($checkSql);
    $stmt->bind_param('i', $invoiceId);
    $stmt->execute();
    $result = $stmt->get_result();
    
    if ($result->num_rows === 0) {
        http_response_code(404);
        echo json_encode(['success' => false, 'error' => 'Proforma not found']);
        return;
    }
    
    $proforma = $result->fetch_assoc();
    
    if ($proforma['status'] !== 'DRAFT') {
        http_response_code(400);
        echo json_encode([
            'success' => false, 
            'error' => 'Can only cancel DRAFT proformas. Current status: ' . $proforma['status']
        ]);
        return;
    }
    
    if ($proforma['total_percentage_paid'] > 0 || $proforma['payment_count'] > 0) {
        http_response_code(400);
        echo json_encode([
            'success' => false, 
            'error' => 'Cannot cancel proforma with payments. Please void payments first.'
        ]);
        return;
    }
    
    $cancelSql = "
        UPDATE proforma_invoice 
        SET 
            status = 'CANCELLED',
            remarks = CONCAT(
                COALESCE(remarks, ''), 
                '\n[CANCELLED by ', ?, ' on ', NOW(), ']'
            )
        WHERE invoice_id = ?
    ";
    
    $stmt = $conn->prepare($cancelSql);
    $stmt->bind_param('si', $userRole, $invoiceId);
    $stmt->execute();
    
    if ($stmt->affected_rows > 0) {
        echo json_encode([
            'success' => true, 
            'message' => 'Proforma cancelled successfully. Quotation is now available for reuse.',
            'invoice_no' => $proforma['invoice_no']
        ]);
    } else {
        echo json_encode([
            'success' => false, 
            'error' => 'Failed to cancel proforma'
        ]);
    }
}

// ============================================================================
// MODIFIED: PAYMENT TRACKING - FULL PAYMENT ONLY + OFM UPDATE
// ============================================================================

/**
 * Record advance payment - FULL PAYMENT ONLY
 * Updates OFM aggregates when PAID
 */
function recordAdvancePayment($conn, $input, $userId, $userRole) {
    if ($userRole !== 'FINANCE' && $userRole !== 'ADMIN') {
        http_response_code(403);
        echo json_encode(['success' => false, 'error' => 'Only Finance can record payments']);
        return;
    }
    
    $invoiceId = (int)$input['invoice_id'];
    $amountPaid = (float)$input['amount_paid'];
    $paymentDate = $input['payment_date'] ?? date('Y-m-d');
    $paymentReference = $input['payment_reference'] ?? '';
    $paymentMethod = $input['payment_method'] ?? 'BANK_TRANSFER';
    $remarks = $input['remarks'] ?? '';
    
    $conn->begin_transaction();
    
    try {
        // Get current proforma details
        $checkSql = "
            SELECT 
                invoice_no,
                operations_file_reference,
                total_xaf,
                payable_amount_xaf,
                total_percentage_paid,
                payment_count,
                status
            FROM proforma_invoice
            WHERE invoice_id = ?
            AND invoice_type = 'PROFORMA'
            FOR UPDATE
        ";
        
        $stmt = $conn->prepare($checkSql);
        $stmt->bind_param('i', $invoiceId);
        $stmt->execute();
        $result = $stmt->get_result();
        
        if ($result->num_rows === 0) {
            throw new Exception('Proforma not found');
        }
        
        $proforma = $result->fetch_assoc();
        
        // Check if already paid
        if ($proforma['status'] === 'PAID') {
            throw new Exception('Invoice is already fully paid');
        }
        
        // Check if status is ISSUED_LOCKED
        if ($proforma['status'] !== 'ISSUED_LOCKED') {
            throw new Exception('Can only pay ISSUED_LOCKED proformas. Current status: ' . $proforma['status']);
        }
        
        // STRICT: Amount must match payable_amount_xaf (FULL payment only)
        $payableAmount = (float)$proforma['payable_amount_xaf'];
        
        if (abs($amountPaid - $payableAmount) > 0.01) {
            throw new Exception(
                'Payment must be for the full amount. ' .
                'Required: ' . number_format($payableAmount, 2) . ' XAF. ' .
                'Provided: ' . number_format($amountPaid, 2) . ' XAF'
            );
        }
        
        // Insert payment record
        $insertPaymentSql = "
            INSERT INTO proforma_payment_history (
                invoice_id,
                payment_number,
                advance_percentage_paid,
                amount_paid_xaf,
                payment_date,
                payment_reference,
                payment_method,
                recorded_by_user_id,
                remarks
            ) VALUES (?, 1, 100, ?, ?, ?, ?, ?, ?)
        ";
        
        $stmt = $conn->prepare($insertPaymentSql);
        $stmt->bind_param('idsssIs',
            $invoiceId,
            $amountPaid,
            $paymentDate,
            $paymentReference,
            $paymentMethod,
            $userId,
            $remarks
        );
        
        $stmt->execute();
        $paymentId = $conn->insert_id;
        
        // Update proforma to PAID status
        $updateInvoiceSql = "
            UPDATE proforma_invoice SET
                total_percentage_paid = 100,
                total_amount_paid_xaf = ?,
                remaining_percentage = 0,
                remaining_amount_xaf = 0,
                payment_count = 1,
                status = 'PAID'
            WHERE invoice_id = ?
        ";
        
        $stmt = $conn->prepare($updateInvoiceSql);
        $stmt->bind_param('di', $amountPaid, $invoiceId);
        $stmt->execute();
        
        // ========================================================================
        // CRITICAL: UPDATE OFM AGGREGATES
        // ========================================================================
        
        $fileRef = $proforma['operations_file_reference'];
        
        // Get current OFM values
        $getOfmSql = "
            SELECT 
                proforma_invoice_id,
                proforma_invoice_amount
            FROM operations_file_master
            WHERE operations_file_reference = ?
        ";
        
        $stmt = $conn->prepare($getOfmSql);
        $stmt->bind_param('s', $fileRef);
        $stmt->execute();
        $ofmData = $stmt->get_result()->fetch_assoc();
        
        // Calculate new aggregate (ADD to existing)
        $currentPriAmount = (float)($ofmData['proforma_invoice_amount'] ?? 0);
        $newPriAmount = $currentPriAmount + $amountPaid;
        
        // Update OFM with latest PRI ID and aggregated amount
        $updateOfmSql = "
            UPDATE operations_file_master
            SET 
                proforma_invoice_id = ?,
                proforma_invoice_amount = ?
            WHERE operations_file_reference = ?
        ";
        
        $stmt = $conn->prepare($updateOfmSql);
        $invoiceIdStr = (string)$invoiceId;
        $stmt->bind_param('sds', $invoiceIdStr, $newPriAmount, $fileRef);
        $stmt->execute();
        
        $conn->commit();
        
        echo json_encode([
            'success' => true,
            'payment_id' => $paymentId,
            'payment_number' => 1,
            'total_paid_percentage' => 100,
            'remaining_percentage' => 0,
            'is_fully_paid' => true,
            'ofm_updated' => true,
            'total_pri_amount' => $newPriAmount,
            'message' => 'Full payment recorded successfully. Proforma closed and OFM updated.'
        ]);
        
    } catch (Exception $e) {
        $conn->rollback();
        http_response_code(400);
        echo json_encode(['success' => false, 'error' => $e->getMessage()]);
    }
}

function getPaymentHistory($conn, $invoiceId) {
    if ($invoiceId <= 0) {
        http_response_code(400);
        echo json_encode(['success' => false, 'error' => 'Invalid invoice ID']);
        return;
    }
    
    $sql = "
        SELECT 
            pph.payment_id,
            pph.payment_number,
            pph.advance_percentage_paid,
            pph.amount_paid_xaf,
            pph.payment_date,
            pph.payment_reference,
            pph.payment_method,
            pph.recorded_at,
            pph.remarks,
            em.full_name as recorded_by_name
        FROM proforma_payment_history pph
        LEFT JOIN employee_master em ON pph.recorded_by_user_id = em.employee_id
        WHERE pph.invoice_id = ?
        ORDER BY pph.payment_number ASC
    ";
    
    $stmt = $conn->prepare($sql);
    $stmt->bind_param('i', $invoiceId);
    $stmt->execute();
    $result = $stmt->get_result();
    
    $payments = [];
    while ($row = $result->fetch_assoc()) {
        $payments[] = [
            'payment_id' => (int)$row['payment_id'],
            'payment_number' => (int)$row['payment_number'],
            'percentage_paid' => (float)$row['advance_percentage_paid'],
            'amount_paid' => (float)$row['amount_paid_xaf'],
            'payment_date' => $row['payment_date'],
            'payment_reference' => $row['payment_reference'],
            'payment_method' => $row['payment_method'],
            'recorded_at' => $row['recorded_at'],
            'recorded_by' => $row['recorded_by_name'],
            'remarks' => $row['remarks']
        ];
    }
    
    echo json_encode([
        'success' => true,
        'payments' => $payments
    ]);
}

function getPaymentSummary($conn, $invoiceId) {
    if ($invoiceId <= 0) {
        http_response_code(400);
        echo json_encode(['success' => false, 'error' => 'Invalid invoice ID']);
        return;
    }
    
    $sql = "
        SELECT 
            total_xaf,
            total_percentage_paid,
            total_amount_paid_xaf,
            remaining_percentage,
            remaining_amount_xaf,
            payment_count,
            status
        FROM proforma_invoice
        WHERE invoice_id = ?
        AND invoice_type = 'PROFORMA'
    ";
    
    $stmt = $conn->prepare($sql);
    $stmt->bind_param('i', $invoiceId);
    $stmt->execute();
    $result = $stmt->get_result();
    
    if ($result->num_rows === 0) {
        http_response_code(404);
        echo json_encode(['success' => false, 'error' => 'Proforma not found']);
        return;
    }
    
    $row = $result->fetch_assoc();
    
    echo json_encode([
        'success' => true,
        'summary' => [
            'invoice_total' => (float)$row['total_xaf'],
            'total_paid_percentage' => (float)$row['total_percentage_paid'],
            'total_paid_amount' => (float)$row['total_amount_paid_xaf'],
            'remaining_percentage' => (float)$row['remaining_percentage'],
            'remaining_amount' => (float)$row['remaining_amount_xaf'],
            'payment_count' => (int)$row['payment_count'],
            'is_fully_paid' => ($row['total_percentage_paid'] >= 100),
            'status' => $row['status']
        ]
    ]);
}

function voidPayment($conn, $paymentId, $userId, $userRole) {
    if ($userRole !== 'FINANCE' && $userRole !== 'ADMIN') {
        http_response_code(403);
        echo json_encode(['success' => false, 'error' => 'Only Finance can void payments']);
        return;
    }
    
    $conn->begin_transaction();
    
    try {
        // Get payment details
        $getPaymentSql = "
            SELECT 
                pph.invoice_id,
                pph.amount_paid_xaf,
                pi.operations_file_reference
            FROM proforma_payment_history pph
            INNER JOIN proforma_invoice pi ON pi.invoice_id = pph.invoice_id
            WHERE pph.payment_id = ?
        ";
        
        $stmt = $conn->prepare($getPaymentSql);
        $stmt->bind_param('i', $paymentId);
        $stmt->execute();
        $result = $stmt->get_result();
        
        if ($result->num_rows === 0) {
            throw new Exception('Payment not found');
        }
        
        $payment = $result->fetch_assoc();
        $invoiceId = $payment['invoice_id'];
        $amountToReverse = (float)$payment['amount_paid_xaf'];
        $fileRef = $payment['operations_file_reference'];
        
        // Delete payment
        $deletePaymentSql = "DELETE FROM proforma_payment_history WHERE payment_id = ?";
        $stmt = $conn->prepare($deletePaymentSql);
        $stmt->bind_param('i', $paymentId);
        $stmt->execute();
        
        // Reset proforma to ISSUED_LOCKED
        $updateInvoiceSql = "
            UPDATE proforma_invoice SET
                total_percentage_paid = 0,
                total_amount_paid_xaf = 0,
                remaining_percentage = 100,
                remaining_amount_xaf = total_xaf,
                payment_count = 0,
                status = 'ISSUED_LOCKED'
            WHERE invoice_id = ?
        ";
        
        $stmt = $conn->prepare($updateInvoiceSql);
        $stmt->bind_param('i', $invoiceId);
        $stmt->execute();
        
        // Reverse OFM aggregates
        $getOfmSql = "
            SELECT proforma_invoice_amount 
            FROM operations_file_master
            WHERE operations_file_reference = ?
        ";
        
        $stmt = $conn->prepare($getOfmSql);
        $stmt->bind_param('s', $fileRef);
        $stmt->execute();
        $ofmData = $stmt->get_result()->fetch_assoc();
        
        $currentPriAmount = (float)($ofmData['proforma_invoice_amount'] ?? 0);
        $newPriAmount = max(0, $currentPriAmount - $amountToReverse);
        
        $updateOfmSql = "
            UPDATE operations_file_master
            SET proforma_invoice_amount = ?
            WHERE operations_file_reference = ?
        ";
        
        $stmt = $conn->prepare($updateOfmSql);
        $stmt->bind_param('ds', $newPriAmount, $fileRef);
        $stmt->execute();
        
        $conn->commit();
        
        echo json_encode([
            'success' => true,
            'message' => 'Payment voided successfully. Proforma reopened for payment.',
            'ofm_reversed' => true,
            'new_pri_total' => $newPriAmount
        ]);
        
    } catch (Exception $e) {
        $conn->rollback();
        http_response_code(400);
        echo json_encode(['success' => false, 'error' => $e->getMessage()]);
    }
}

// ============================================================================
// UTILITY FUNCTIONS
// ============================================================================

function determineWorkflowStatus($status, $approvalStatus) {
    if ($status === 'DRAFT' && is_null($approvalStatus)) return 'DRAFT';
    if ($status === 'DRAFT' && $approvalStatus === 'PENDING') return 'SUBMITTED';
    if ($status === 'DRAFT' && $approvalStatus === 'APPROVED') return 'APPROVED';
    if ($status === 'DRAFT' && $approvalStatus === 'REJECTED') return 'REJECTED';
    if ($status === 'ISSUED_LOCKED') return 'ISSUED';
    if ($status === 'PAID') return 'PAID';
    if ($status === 'CANCELLED') return 'CANCELLED';
    return 'UNKNOWN';
}

function determinePaymentStatus($totalPaidPercentage, $paymentCount) {
    if ($totalPaidPercentage >= 100) return 'FULLY_PAID';
    if ($totalPaidPercentage > 0) return 'PARTIALLY_PAID (' . $paymentCount . ' payments)';
    return 'UNPAID';
}

function generateProformaNumber($conn) {
    $prefix = 'SLAS-PI-';
    $year = date('y');
    
    $sql = "
        SELECT invoice_no 
        FROM proforma_invoice 
        WHERE invoice_type = 'PROFORMA'
        AND invoice_no LIKE ?
        ORDER BY invoice_id DESC 
        LIMIT 1
    ";
    
    $stmt = $conn->prepare($sql);
    $pattern = $prefix . $year . '%';
    $stmt->bind_param('s', $pattern);
    $stmt->execute();
    $result = $stmt->get_result();
    
    if ($result->num_rows > 0) {
        $last = $result->fetch_assoc()['invoice_no'];
        $lastNum = (int)substr($last, -4);
        $newNum = $lastNum + 1;
    } else {
        $newNum = 1;
    }
    
    return $prefix . $year . str_pad((string)$newNum, 4, '0', STR_PAD_LEFT);
}