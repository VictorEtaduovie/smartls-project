<?php
/**
 * ============================================================================
 * SMART LS - FINAL INVOICE API v5.0 (OFM Integration with PRI Deduction)
 * ============================================================================
 * NEW RULES:
 * 1. FI creation reads OFM.proforma_invoice_amount (total PAID PRIs)
 * 2. Balance = FI Amount - OFM PRI Amount
 * 3. When FI ISSUED_LOCKED → update OFM with FI details
 * 4. Partial payments allowed on FI
 * 5. Smart Receivables reads from OFM (not invoice_master)
 * ============================================================================
 */

declare(strict_types=1);

header('Content-Type: application/json');
require_once __DIR__ . '/../../includes/init.php';

// ============================================================================
// AUTHENTICATION & ROLE CHECK
// ============================================================================

if (!isset($_SESSION['auth']['user_id'])) {
    http_response_code(401);
    echo json_encode(['success' => false, 'error' => 'Unauthorized']);
    exit;
}

$method = $_SERVER['REQUEST_METHOD'];
$action = $_GET['action'] ?? '';
$userRole = $_SESSION['auth']['role'] ?? '';

// Role-based restrictions
$financeActions = ['save_invoice', 'submit_invoice'];
$managementActions = ['approve_invoice', 'reject_invoice'];

if (in_array($action, $financeActions) && !in_array($userRole, ['FINANCE', 'ADMIN'])) {
    http_response_code(403);
    echo json_encode(['success' => false, 'error' => 'Only FINANCE role can perform this action']);
    exit;
}

if (in_array($action, $managementActions) && !in_array($userRole, ['MANAGEMENT', 'ADMIN'])) {
    http_response_code(403);
    echo json_encode(['success' => false, 'error' => 'Only MANAGEMENT role can perform this action']);
    exit;
}

try {
    $conn = db();
    
    switch ($action) {
        case 'get_operations_files':
            getOperationsFiles($conn);
            break;
            
        case 'get_file_details':
            getFileDetails($conn);
            break;
            
        case 'get_financial_dictionary':
            getFinancialDictionary($conn);
            break;
            
        case 'get_all_invoices':
            getAllInvoices($conn);
            break;
            
        case 'get_invoice':
            getInvoice($conn);
            break;
            
        case 'save_invoice':
            saveInvoice($conn);
            break;
            
        case 'submit_invoice':
            submitInvoice($conn);
            break;
            
        case 'approve_invoice':
            approveInvoice($conn);
            break;
            
        case 'reject_invoice':
            rejectInvoice($conn);
            break;
            
        case 'get_kpis':
            getKPIs($conn);
            break;
            
        default:
            throw new Exception('Invalid action');
    }
    
} catch (Exception $e) {
    http_response_code(500);
    echo json_encode([
        'success' => false,
        'error' => $e->getMessage()
    ]);
}

// ============================================================================
// GET OPERATIONS FILES FOR DROPDOWN
// ============================================================================

function getOperationsFiles($conn) {
    $sql = "SELECT 
                operations_file_reference,
                client_bill_to,
                service_type,
                commodity,
                margin,
                client_id
            FROM operations_file_master 
            WHERE operations_status IN ('OPERATIONALLY_COMPLETED', 'FINANCIALLY_PENDING')
            ORDER BY created_at DESC";
    
    $result = $conn->query($sql);
    $files = [];
    
    while ($row = $result->fetch_assoc()) {
        $files[] = $row;
    }
    
    echo json_encode([
        'success' => true,
        'data' => $files
    ]);
}

// ============================================================================
// MODIFIED: GET FILE DETAILS WITH PRI DEDUCTION
// ============================================================================

function getFileDetails($conn) {
    /**
     * NEW LOGIC:
     * 1. Get operations file details
     * 2. Read OFM.proforma_invoice_amount (total PAID PRIs)
     * 3. Get lines from latest PRI OR quote
     * 4. Calculate Balance = Total - PRI Amount
     */
    
    $fileRef = $_GET['file_ref'] ?? '';
    
    if (empty($fileRef)) {
        throw new Exception('File reference required');
    }
    
    // Get operations file details + PRI aggregate
    $sql = "SELECT 
                ofm.*,
                cm.client_name,
                cm.address,
                cm.niu
            FROM operations_file_master ofm
            LEFT JOIN client_master cm ON cm.client_id = ofm.client_id
            WHERE ofm.operations_file_reference = ?
            LIMIT 1";
    
    $stmt = $conn->prepare($sql);
    $stmt->bind_param('s', $fileRef);
    $stmt->execute();
    $fileData = $stmt->get_result()->fetch_assoc();
    
    if (!$fileData) {
        throw new Exception('File not found');
    }
    
    // Get total PAID PRI amount from OFM
    $totalPriAmount = (float)($fileData['proforma_invoice_amount'] ?? 0);
    
    // Get lines - prioritize latest PAID proforma, fallback to quote
    $lines = [];
    
    // First, try to get lines from latest PAID proforma
    $sql = "SELECT 
                pil.*
            FROM proforma_invoice_lines pil
            INNER JOIN proforma_invoice pi ON pi.invoice_id = pil.invoice_id
            WHERE pi.operations_file_reference = ?
            AND pi.invoice_type = 'PROFORMA'
            AND pi.status = 'PAID'
            ORDER BY pi.created_at DESC
            LIMIT 1";
    
    $stmt = $conn->prepare($sql);
    $stmt->bind_param('s', $fileRef);
    $stmt->execute();
    $priResult = $stmt->get_result();
    
    if ($priResult->num_rows > 0) {
        // Get invoice_id for fetching all lines
        $firstLine = $priResult->fetch_assoc();
        $invoiceId = $firstLine['invoice_id'];
        
        // Fetch all lines for this proforma
        $sql = "SELECT * FROM proforma_invoice_lines WHERE invoice_id = ? ORDER BY line_no ASC";
        $stmt = $conn->prepare($sql);
        $stmt->bind_param('i', $invoiceId);
        $stmt->execute();
        $linesResult = $stmt->get_result();
        
        while ($row = $linesResult->fetch_assoc()) {
            $lines[] = [
                'dict_code' => $row['dict_code'],
                'description' => $row['description'],
                'qty' => $row['qty'],
                'unit_price_xaf' => $row['unit_price_xaf'],
                'line_total_xaf' => $row['line_total_xaf'],
                'vat_applicable' => $row['vat_applicable'],
                'vat_amount_xaf' => $row['vat_amount_xaf']
            ];
        }
    } else {
        // Fallback to margin pricing (quote)
        $sql = "SELECT 
                    msl.*
                FROM marginpricing_simulation_lines msl
                INNER JOIN marginpricing_simulations ms ON ms.id = msl.marginpricing_simulation_id
                WHERE ms.operations_file_reference = ?
                AND ms.status = 'APPROVED'
                ORDER BY msl.line_no ASC";
        
        $stmt = $conn->prepare($sql);
        $stmt->bind_param('s', $fileRef);
        $stmt->execute();
        $linesResult = $stmt->get_result();
        
        while ($row = $linesResult->fetch_assoc()) {
            $lines[] = [
                'dict_code' => $row['item_code'],
                'description' => $row['item_description'],
                'qty' => $row['qty'],
                'unit_price_xaf' => $row['sell_unit'],
                'line_total_xaf' => $row['sell_total_ht'],
                'vat_applicable' => $row['vat_applicable'],
                'vat_amount_xaf' => $row['sell_total_vat']
            ];
        }
    }
    
    // Get OCR cost from margin simulation
    $sql = "SELECT 
                SUM(msl.cost_total_ht) as ocr_amount,
                ms.simulation_ref
            FROM marginpricing_simulation_lines msl
            INNER JOIN marginpricing_simulations ms ON ms.id = msl.marginpricing_simulation_id
            WHERE ms.operations_file_reference = ?
            AND ms.status = 'APPROVED'
            GROUP BY ms.id, ms.simulation_ref
            LIMIT 1";
    
    $stmt = $conn->prepare($sql);
    $stmt->bind_param('s', $fileRef);
    $stmt->execute();
    $ocrData = $stmt->get_result()->fetch_assoc();
    
    echo json_encode([
        'success' => true,
        'data' => [
            'file' => $fileData,
            'lines' => $lines,
            'total_pri_amount_xaf' => $totalPriAmount,
            'ocr_amount' => $ocrData['ocr_amount'] ?? 0,
            'quote_ref' => $ocrData['simulation_ref'] ?? null
        ]
    ]);
}

// ============================================================================
// GET FINANCIAL DICTIONARY (UNCHANGED)
// ============================================================================

function getFinancialDictionary($conn) {
    $search = $_GET['search'] ?? '';
    
    $sql = "SELECT 
                code,
                name_en as description
            FROM financial_dictionary";
    
    if (!empty($search)) {
        $sql .= " WHERE name_en LIKE ? OR code LIKE ?";
        $stmt = $conn->prepare($sql);
        $searchParam = "%{$search}%";
        $stmt->bind_param('ss', $searchParam, $searchParam);
        $stmt->execute();
        $result = $stmt->get_result();
    } else {
        $result = $conn->query($sql);
    }
    
    $items = [];
    while ($row = $result->fetch_assoc()) {
        $items[] = $row;
    }
    
    echo json_encode([
        'success' => true,
        'data' => $items
    ]);
}

// ============================================================================
// GET ALL INVOICES (UNCHANGED)
// ============================================================================

function getAllInvoices($conn) {
    $sql = "SELECT 
                im.*,
                cm.client_name,
                ofm.commodity,
                ofm.margin as file_margin,
                (SELECT SUM(msl.cost_total_ht) 
                 FROM marginpricing_simulation_lines msl
                 INNER JOIN marginpricing_simulations ms ON ms.id = msl.marginpricing_simulation_id
                 WHERE ms.operations_file_reference = im.operations_file_reference
                 AND ms.status = 'APPROVED'
                 LIMIT 1) as ocr_cost
            FROM invoice_master im
            LEFT JOIN client_master cm ON cm.client_id = im.client_id
            LEFT JOIN operations_file_master ofm ON ofm.operations_file_reference = im.operations_file_reference
            ORDER BY im.created_at DESC";
    
    $result = $conn->query($sql);
    $invoices = [];
    
    while ($row = $result->fetch_assoc()) {
        $row['margin_amount'] = floatval($row['subtotal_xaf']) - floatval($row['ocr_cost'] ?? 0);
        $invoices[] = $row;
    }
    
    echo json_encode([
        'success' => true,
        'data' => $invoices
    ]);
}

// ============================================================================
// MODIFIED: GET SINGLE INVOICE WITH PRI DEDUCTION
// ============================================================================

function getInvoice($conn) {
    $invoiceId = intval($_GET['invoice_id'] ?? 0);
    
    if ($invoiceId <= 0) {
        throw new Exception('Invalid invoice ID');
    }
    
    // Get invoice master
    $sql = "SELECT 
                im.*,
                cm.client_name,
                cm.address,
                cm.niu,
                ofm.proforma_invoice_amount
            FROM invoice_master im
            LEFT JOIN client_master cm ON cm.client_id = im.client_id
            LEFT JOIN operations_file_master ofm ON ofm.operations_file_reference = im.operations_file_reference
            WHERE im.invoice_id = ?
            LIMIT 1";
    
    $stmt = $conn->prepare($sql);
    $stmt->bind_param('i', $invoiceId);
    $stmt->execute();
    $invoice = $stmt->get_result()->fetch_assoc();
    
    if (!$invoice) {
        throw new Exception('Invoice not found');
    }
    
    // Get invoice lines
    $sql = "SELECT * FROM invoice_lines WHERE invoice_id = ? ORDER BY line_id ASC";
    $stmt = $conn->prepare($sql);
    $stmt->bind_param('i', $invoiceId);
    $stmt->execute();
    $linesResult = $stmt->get_result();
    
    $lines = [];
    while ($row = $linesResult->fetch_assoc()) {
        $lines[] = $row;
    }
    
    // Get OCR cost
    $sql = "SELECT 
                SUM(msl.cost_total_ht) as ocr_amount
            FROM marginpricing_simulation_lines msl
            INNER JOIN marginpricing_simulations ms ON ms.id = msl.marginpricing_simulation_id
            WHERE ms.operations_file_reference = ?
            AND ms.status = 'APPROVED'";
    
    $stmt = $conn->prepare($sql);
    $fileRef = $invoice['operations_file_reference'];
    $stmt->bind_param('s', $fileRef);
    $stmt->execute();
    $ocrData = $stmt->get_result()->fetch_assoc();
    
    // Get PRI amount from OFM
    $totalPriAmount = (float)($invoice['proforma_invoice_amount'] ?? 0);
    
    echo json_encode([
        'success' => true,
        'data' => [
            'invoice' => $invoice,
            'lines' => $lines,
            'ocr_amount' => $ocrData['ocr_amount'] ?? 0,
            'total_pri_amount_xaf' => $totalPriAmount
        ]
    ]);
}

// ============================================================================
// MODIFIED: SAVE INVOICE WITH PRI DEDUCTION
// ============================================================================

function saveInvoice($conn) {
    $userRole = $_SESSION['auth']['role'] ?? '';
    if (!in_array($userRole, ['FINANCE', 'ADMIN'])) {
        throw new Exception('Only FINANCE role can create/edit invoices');
    }
    
    $input = json_decode(file_get_contents('php://input'), true);
    
    $invoiceId = intval($input['invoice_id'] ?? 0);
    $fileRef = $input['operations_file_reference'] ?? '';
    $clientId = $input['client_id'] ?? '';
    $issueDate = $input['issue_date'] ?? date('Y-m-d H:i:s');
    $dueDate = $input['due_date'] ?? null;
    $currency = $input['currency'] ?? 'XAF';
    $subtotal = floatval($input['subtotal_xaf'] ?? 0);
    $vat = floatval($input['vat_xaf'] ?? 0);
    $total = floatval($input['total_xaf'] ?? 0);
    
    // NEW: Get PRI amount from input (passed by frontend)
    $totalPriAmount = floatval($input['total_pri_amount_xaf'] ?? 0);
    
    // NEW: Calculate payable amount (after PRI deduction)
    $payableAmount = $total - $totalPriAmount;
    $advancePercentage = 0;
    
    if ($total > 0) {
        $advancePercentage = ($totalPriAmount / $total) * 100;
    }
    
    $bankDetails = $input['bank_details'] ?? '';
    $remarks = $input['remarks'] ?? '';
    $lines = $input['lines'] ?? [];
    $linkedQuoteRef = $input['linked_quote_ref'] ?? '';
    
    if (empty($fileRef) || empty($clientId)) {
        throw new Exception('File reference and client are required');
    }
    
    $conn->begin_transaction();
    
    try {
        $userId = intval($_SESSION['auth']['user_id']);
        
        if ($invoiceId > 0) {
            // Update existing invoice
            $sql = "UPDATE invoice_master SET
                        operations_file_reference = ?,
                        linked_quote_ref = ?,
                        client_id = ?,
                        issue_date = ?,
                        due_date = ?,
                        currency = ?,
                        subtotal_xaf = ?,
                        vat_xaf = ?,
                        total_xaf = ?,
                        advance_percentage = ?,
                        payable_amount_xaf = ?,
                        bank_details = ?,
                        remarks = ?
                    WHERE invoice_id = ? AND status = 'DRAFT'";
            
            $stmt = $conn->prepare($sql);
            $stmt->bind_param('ssssssdddidsi',
                $fileRef, $linkedQuoteRef, $clientId, $issueDate, $dueDate, $currency,
                $subtotal, $vat, $total, $advancePercentage, $payableAmount,
                $bankDetails, $remarks, $invoiceId
            );
            $stmt->execute();
            
            if ($stmt->affected_rows === 0 && $invoiceId > 0) {
                $checkSql = "SELECT invoice_id FROM invoice_master WHERE invoice_id = ?";
                $checkStmt = $conn->prepare($checkSql);
                $checkStmt->bind_param('i', $invoiceId);
                $checkStmt->execute();
                if ($checkStmt->get_result()->num_rows === 0) {
                    throw new Exception('Invoice not found');
                } else {
                    throw new Exception('Invoice not in DRAFT status');
                }
            }
            
            // Delete existing lines
            $stmt = $conn->prepare("DELETE FROM invoice_lines WHERE invoice_id = ?");
            $stmt->bind_param('i', $invoiceId);
            $stmt->execute();
            
        } else {
            // Generate invoice number
            $sql = "SELECT MAX(CAST(SUBSTRING(invoice_no, 9) AS UNSIGNED)) as max_num 
                    FROM invoice_master 
                    WHERE invoice_no LIKE 'SLAS-FI-%'";
            $result = $conn->query($sql);
            $row = $result->fetch_assoc();
            $nextNum = (intval($row['max_num'] ?? 0)) + 1;
            $invoiceNo = 'SLAS-FI-' . str_pad((string)$nextNum, 4, '0', STR_PAD_LEFT);
            
            // Insert new invoice
            $sql = "INSERT INTO invoice_master (
                        invoice_no, invoice_type, operations_file_reference, linked_quote_ref,
                        client_id, issue_date, due_date, currency,
                        subtotal_xaf, vat_xaf, total_xaf, advance_percentage,
                        payable_amount_xaf, bank_details, remarks, status,
                        approval_status, created_by_user_id, created_at
                    ) VALUES (?, 'INVOICE', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'DRAFT', 'PENDING', ?, NOW())";
            
            $stmt = $conn->prepare($sql);
            $stmt->bind_param('sssssssdddddssi',
                $invoiceNo, $fileRef, $linkedQuoteRef, $clientId, $issueDate, $dueDate, $currency,
                $subtotal, $vat, $total, $advancePercentage, $payableAmount,
                $bankDetails, $remarks, $userId
            );
            $stmt->execute();
            $invoiceId = $conn->insert_id;
        }
        
        // Insert invoice lines
        foreach ($lines as $line) {
            $dictCode = $line['dict_code'] ?? '';
            $description = $line['description'] ?? '';
            $qty = floatval($line['qty'] ?? 0);
            $unitPrice = floatval($line['unit_price_xaf'] ?? 0);
            $lineTotal = floatval($line['line_total_xaf'] ?? 0);
            $vatAmount = floatval($line['vat_amount_xaf'] ?? 0);
            
            $sql = "INSERT INTO invoice_lines (
                        invoice_id, dict_code, description, qty,
                        unit_price_xaf, line_total_xaf, vat_amount_xaf, created_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, NOW())";
            
            $stmt = $conn->prepare($sql);
            $stmt->bind_param('issdddd',
                $invoiceId, $dictCode, $description, $qty,
                $unitPrice, $lineTotal, $vatAmount
            );
            $stmt->execute();
        }
        
        $conn->commit();
        
        echo json_encode([
            'success' => true,
            'message' => 'Invoice saved as draft',
            'invoice_id' => $invoiceId
        ]);
        
    } catch (Exception $e) {
        $conn->rollback();
        throw $e;
    }
}

// ============================================================================
// SUBMIT INVOICE (UNCHANGED)
// ============================================================================

function submitInvoice($conn) {
    $userRole = $_SESSION['auth']['role'] ?? '';
    if (!in_array($userRole, ['FINANCE', 'ADMIN'])) {
        throw new Exception('Only FINANCE role can submit invoices');
    }
    
    $input = json_decode(file_get_contents('php://input'), true);
    $invoiceId = intval($input['invoice_id'] ?? 0);
    
    if ($invoiceId <= 0) {
        throw new Exception('Invalid invoice ID');
    }
    
    $sql = "UPDATE invoice_master 
            SET approval_status = 'PENDING'
            WHERE invoice_id = ? AND status = 'DRAFT'";
    
    $stmt = $conn->prepare($sql);
    $stmt->bind_param('i', $invoiceId);
    $stmt->execute();
    
    if ($stmt->affected_rows === 0) {
        throw new Exception('Invoice not found or already submitted');
    }
    
    echo json_encode([
        'success' => true,
        'message' => 'Invoice submitted for approval'
    ]);
}

// ============================================================================
// MODIFIED: APPROVE INVOICE AND UPDATE OFM
// ============================================================================

function approveInvoice($conn) {
    $userRole = $_SESSION['auth']['role'] ?? '';
    if (!in_array($userRole, ['MANAGEMENT', 'ADMIN'])) {
        throw new Exception('Only MANAGEMENT role can approve invoices');
    }
    
    $input = json_decode(file_get_contents('php://input'), true);
    $invoiceId = intval($input['invoice_id'] ?? 0);
    
    if ($invoiceId <= 0) {
        throw new Exception('Invalid invoice ID');
    }
    
    $conn->begin_transaction();
    
    try {
        $userId = intval($_SESSION['auth']['user_id']);
        
        // Get invoice details for OFM update
        $sql = "SELECT 
                    operations_file_reference, 
                    invoice_no, 
                    total_xaf, 
                    subtotal_xaf, 
                    due_date,
                    payable_amount_xaf
                FROM invoice_master 
                WHERE invoice_id = ?";
        $stmt = $conn->prepare($sql);
        $stmt->bind_param('i', $invoiceId);
        $stmt->execute();
        $invoice = $stmt->get_result()->fetch_assoc();
        
        if (!$invoice) {
            throw new Exception('Invoice not found');
        }
        
        // Approve invoice
        $sql = "UPDATE invoice_master 
                SET approval_status = 'APPROVED',
                    status = 'ISSUED_LOCKED',
                    approved_by_user_id = ?,
                    approved_at = NOW()
                WHERE invoice_id = ? AND approval_status = 'PENDING'";
        
        $stmt = $conn->prepare($sql);
        $stmt->bind_param('ii', $userId, $invoiceId);
        $stmt->execute();
        
        if ($stmt->affected_rows === 0) {
            throw new Exception('Invoice not found or not pending approval');
        }
        
        // Get OCR cost to calculate final margin
        $sql = "SELECT SUM(msl.cost_total_ht) as ocr_cost
                FROM marginpricing_simulation_lines msl
                INNER JOIN marginpricing_simulations ms ON ms.id = msl.marginpricing_simulation_id
                WHERE ms.operations_file_reference = ?
                AND ms.status = 'APPROVED'";
        
        $stmt = $conn->prepare($sql);
        $fileRef = $invoice['operations_file_reference'];
        $stmt->bind_param('s', $fileRef);
        $stmt->execute();
        $ocrData = $stmt->get_result()->fetch_assoc();
        
        $actualMargin = floatval($invoice['subtotal_xaf']) - floatval($ocrData['ocr_cost'] ?? 0);
        
        // ========================================================================
        // CRITICAL: UPDATE OFM WITH FI DETAILS
        // ========================================================================
        $sql = "UPDATE operations_file_master 
                SET margin = ?,
                    final_invoice_id = ?,
                    final_invoice_amount = ?,
                    final_invoice_due_date = ?,
                    operations_status = 'FINANCIALLY_PENDING'
                WHERE operations_file_reference = ?";
        
        $stmt = $conn->prepare($sql);
        $invoiceIdStr = (string)$invoiceId;
        $stmt->bind_param('dsdss', 
            $actualMargin, 
            $invoiceIdStr, 
            $invoice['total_xaf'], 
            $invoice['due_date'], 
            $fileRef
        );
        $stmt->execute();
        
        $conn->commit();
        
        echo json_encode([
            'success' => true,
            'message' => 'Invoice approved and OFM updated successfully'
        ]);
        
    } catch (Exception $e) {
        $conn->rollback();
        throw $e;
    }
}

// ============================================================================
// REJECT INVOICE (UNCHANGED)
// ============================================================================

function rejectInvoice($conn) {
    $userRole = $_SESSION['auth']['role'] ?? '';
    if (!in_array($userRole, ['MANAGEMENT', 'ADMIN'])) {
        throw new Exception('Only MANAGEMENT role can reject invoices');
    }
    
    $input = json_decode(file_get_contents('php://input'), true);
    $invoiceId = intval($input['invoice_id'] ?? 0);
    $reason = $input['reason'] ?? '';
    
    if ($invoiceId <= 0) {
        throw new Exception('Invalid invoice ID');
    }
    
    $sql = "UPDATE invoice_master 
            SET approval_status = 'REJECTED',
                status = 'DRAFT',
                remarks = CONCAT(COALESCE(remarks, ''), '\n\nREJECTED: ', ?)
            WHERE invoice_id = ? AND approval_status = 'PENDING'";
    
    $stmt = $conn->prepare($sql);
    $stmt->bind_param('si', $reason, $invoiceId);
    $stmt->execute();
    
    if ($stmt->affected_rows === 0) {
        throw new Exception('Invoice not found or not pending approval');
    }
    
    echo json_encode([
        'success' => true,
        'message' => 'Invoice rejected and returned to draft'
    ]);
}

// ============================================================================
// GET KPIs (UNCHANGED)
// ============================================================================

function getKPIs($conn) {
    $startOfMonth = date('Y-m-01 00:00:00');
    $endOfMonth = date('Y-m-t 23:59:59');
    
    $sql = "SELECT 
                COALESCE(SUM(total_xaf), 0) as total_invoiced,
                COALESCE(SUM(subtotal_xaf), 0) as total_revenue
            FROM invoice_master
            WHERE approval_status = 'APPROVED'
            AND status IN ('ISSUED_LOCKED', 'PARTIALLY_PAID', 'PAID')
            AND issue_date BETWEEN ? AND ?";
    
    $stmt = $conn->prepare($sql);
    $stmt->bind_param('ss', $startOfMonth, $endOfMonth);
    $stmt->execute();
    $revenueData = $stmt->get_result()->fetch_assoc();
    
    $sql = "SELECT 
                COALESCE(SUM(msl.cost_total_ht), 0) as total_cost
            FROM invoice_master im
            INNER JOIN marginpricing_simulations ms ON ms.simulation_ref = im.linked_quote_ref
            INNER JOIN marginpricing_simulation_lines msl ON msl.marginpricing_simulation_id = ms.id
            WHERE im.approval_status = 'APPROVED'
            AND im.issue_date BETWEEN ? AND ?
            AND ms.status = 'APPROVED'";
    
    $stmt = $conn->prepare($sql);
    $stmt->bind_param('ss', $startOfMonth, $endOfMonth);
    $stmt->execute();
    $costData = $stmt->get_result()->fetch_assoc();
    
    $sql = "SELECT 
                COALESCE(SUM(payable_amount_xaf), 0) as outstanding
            FROM invoice_master
            WHERE approval_status = 'APPROVED'
            AND status IN ('ISSUED_LOCKED', 'PARTIALLY_PAID')";
    
    $result = $conn->query($sql);
    $outstandingData = $result->fetch_assoc();
    
    $totalRevenue = floatval($revenueData['total_revenue']);
    $totalCost = floatval($costData['total_cost']);
    $netMargin = $totalRevenue - $totalCost;
    
    echo json_encode([
        'success' => true,
        'data' => [
            'total_invoiced' => floatval($revenueData['total_invoiced']),
            'total_revenue' => $totalRevenue,
            'total_cost' => $totalCost,
            'net_margin' => $netMargin,
            'outstanding' => floatval($outstandingData['outstanding'])
        ]
    ]);
}