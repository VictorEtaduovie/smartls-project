<?php
declare(strict_types=1);

require_once __DIR__ . '/../../includes/init.php';
require_once __DIR__ . '/../../includes/role_guard.php';
require_role(['ADMIN', 'FINANCE', 'MANAGEMENT', 'OPERATIONS']);

header('Content-Type: application/json; charset=utf-8');
mysqli_report(MYSQLI_REPORT_ERROR | MYSQLI_REPORT_STRICT);

function out(bool $ok, array $extra = [], int $code = 200): void {
    http_response_code($code);
    echo json_encode(array_merge(['ok' => $ok], $extra));
    exit;
}

function norm_str($v): ?string {
    $s = trim((string)($v ?? ''));
    return $s === '' ? null : $s;
}

function require_str($v, string $field): string {
    $s = trim((string)($v ?? ''));
    if ($s === '') out(false, ['error' => "Missing required field: {$field}"], 422);
    return $s;
}

function next_supplier_id(mysqli $conn): string {
    $prefix = 'SLAS-SS-';
    $res = $conn->query("SELECT supplier_id FROM supplier_master WHERE supplier_id LIKE 'SLAS-SS-%' ORDER BY supplier_id DESC LIMIT 1");
    $last = $res ? ($res->fetch_assoc()['supplier_id'] ?? null) : null;

    if (!$last) return $prefix . '0001401';

    $num = (int)preg_replace('/\D+/', '', $last);
    $num++;
    return $prefix . str_pad((string)$num, 7, '0', STR_PAD_LEFT);
}

// ------------------------------------
// Bootstrap
// ------------------------------------
$conn = db();
$conn->set_charset('utf8mb4');

$userId = (int)($_SESSION['auth']['user_id'] ?? 0);
$empId  = $_SESSION['auth']['employee_id'] ?? null;

if ($userId <= 0) out(false, ['error' => 'Session invalid'], 401);

// Payload extraction
$payloadRaw = $_POST['payload'] ?? '';
$data = json_decode((string)$payloadRaw, true);
if (!is_array($data)) out(false, ['error' => 'Invalid payload JSON'], 400);

// --- 1. Identity Fields ---
$supplierIdRaw = trim((string)($data['supplier_id'] ?? ''));
$isNew = ($supplierIdRaw === '' || strtoupper($supplierIdRaw) === 'SLAS-SS-NEW' || strtoupper($supplierIdRaw) === 'SLAS-SS-AUTO');

$supplierName  = require_str($data['supplier_name'] ?? null, 'supplier_name');
$supplierType  = require_str($data['supplier_type'] ?? null, 'supplier_type');
$contactPerson = require_str($data['contact_person'] ?? null, 'contact_person');
$contactEmail  = require_str($data['contact_email'] ?? null, 'contact_email');
$contactPhone  = require_str($data['contact_phone'] ?? null, 'contact_phone');
$address       = require_str($data['address'] ?? null, 'address');

$paymentMethod = require_str($data['payment_method'] ?? null, 'payment_method');
$termsDays     = (int)($data['payment_terms_days'] ?? 30);

// Optional fields
$niu           = norm_str($data['niu'] ?? null);
$rccm          = norm_str($data['rccm'] ?? null);
$country       = norm_str($data['country'] ?? 'Cameroon') ?? 'Cameroon';

$bankName      = norm_str($data['bank_name'] ?? null);
$accountNumber = norm_str($data['account_number'] ?? null);
$accountName   = norm_str($data['account_name'] ?? null);

$momoNetwork   = norm_str($data['momo_network'] ?? null);
$momoNumber    = norm_str($data['momo_number'] ?? null);

$rating        = isset($data['rating']) ? (int)$data['rating'] : 0;
$rating        = max(0, min(5, $rating));
$evalNotes     = norm_str($data['evaluation_notes'] ?? null);

$status = strtoupper(trim((string)($data['status'] ?? 'ACTIVE')));
if (!in_array($status, ['ACTIVE', 'DEACTIVATED'], true)) $status = 'ACTIVE';
$deactReason = norm_str($data['deactivation_reason'] ?? null);

$documents = $data['documents'] ?? [];
if (!is_array($documents)) $documents = [];

// Validation Logic
if ($paymentMethod === 'MOBILE_MONEY') {
    if (!$momoNetwork || !$momoNumber) out(false, ['error' => 'Mobile Money selected: momo_network and momo_number are required'], 422);
}
if (in_array($paymentMethod, ['BANK_TRANSFER','CHEQUE'], true)) {
    if (!$bankName || !$accountNumber) out(false, ['error' => 'Bank/Cheque selected: bank_name and account_number are required'], 422);
}

// ------------------------------------
// TRANSACTION START
// ------------------------------------
$conn->begin_transaction();

try {
    // --- 2. Save Supplier Profile ---
    if ($isNew) {
        $supplierId = next_supplier_id($conn);
        $sql = "INSERT INTO supplier_master (
                  supplier_id, supplier_name, supplier_type,
                  contact_person, contact_email, contact_phone,
                  niu, rccm, address, country,
                  payment_method, payment_terms_days,
                  bank_name, account_number, account_name,
                  momo_network, momo_number,
                  rating, evaluation_notes,
                  cached_payables, status, deactivation_reason,
                  created_at, created_by, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0.00, ?, ?, NOW(), ?, NOW())";

        $stmt = $conn->prepare($sql);
        // Correct Count: 22 placeholders = 22 chars
        $types = "sssssssssssisssssisssi";
        $stmt->bind_param($types,
            $supplierId, $supplierName, $supplierType,
            $contactPerson, $contactEmail, $contactPhone,
            $niu, $rccm, $address, $country,
            $paymentMethod, $termsDays,
            $bankName, $accountNumber, $accountName,
            $momoNetwork, $momoNumber,
            $rating, $evalNotes,
            $status, $deactReason, $userId
        );
        $stmt->execute();
        $stmt->close();

    } else {
        $supplierId = $supplierIdRaw;
        $sql = "UPDATE supplier_master SET
                  supplier_name=?, supplier_type=?,
                  contact_person=?, contact_email=?, contact_phone=?,
                  niu=?, rccm=?, address=?, country=?,
                  payment_method=?, payment_terms_days=?,
                  bank_name=?, account_number=?, account_name=?,
                  momo_network=?, momo_number=?,
                  rating=?, evaluation_notes=?,
                  status=?, deactivation_reason=?, updated_at=NOW()
                WHERE supplier_id=? LIMIT 1";

        $stmt = $conn->prepare($sql);
        // Correct Count: 21 placeholders = 21 chars
        $types = "ssssssssssisssssissss";
        $stmt->bind_param($types,
            $supplierName, $supplierType,
            $contactPerson, $contactEmail, $contactPhone,
            $niu, $rccm, $address, $country,
            $paymentMethod, $termsDays,
            $bankName, $accountNumber, $accountName,
            $momoNetwork, $momoNumber,
            $rating, $evalNotes,
            $status, $deactReason, $supplierId
        );
        $stmt->execute();
        $stmt->close();
    }

    // --- 3. Document Vault Integration ---
    
    // Create Folder: uploads/document_vault/SUPPLIERS/{SupplierID}/
    $vaultBase = __DIR__ . "/../../uploads/document_vault/SUPPLIERS/{$supplierId}/";
    
    if (!is_dir($vaultBase)) {
        if (!mkdir($vaultBase, 0755, true)) {
            throw new RuntimeException("Failed to create vault folder for supplier.");
        }
    }

    // Prepare Vault Insert Statement (14 placeholders)
    $vaultInsert = $conn->prepare("INSERT INTO document_vault (
        doc_uid, context, supplier_id, supplier_name,
        doc_type, doc_ref, phys_location,
        status, version_no, original_filename, stored_filename, 
        stored_path, mime_type, file_size, 
        created_by_user_id, created_by_employee_id, created_at
    ) VALUES (?, 'SUPPLIER', ?, ?, ?, ?, ?, 'PENDING', ?, ?, ?, ?, ?, ?, ?, ?, NOW())");

    foreach ($documents as $idx => $d) {
        if (!is_array($d)) continue;

        $docType = strtoupper(trim((string)($d['document_type'] ?? 'OTHER')));
        $mode    = strtoupper(trim((string)($d['storage_mode'] ?? 'DIGITAL')));
        
        // Generate Unique ID
        $docUid = "SLAS-DOC-" . mt_rand(10000, 99999);
        $version = 1; 

        $filePath = null;
        $origName = null;
        $storedName = null;
        $mime = null;
        $size = 0;
        $phyRef = null;

        if ($mode === 'PHYSICAL') {
            $phyRef = norm_str($d['physical_ref'] ?? null);
            if (!$phyRef) throw new RuntimeException("Physical reference missing at index {$idx}");
            $origName = "Physical Record";
            $storedName = "N/A";
            $filePath = "ARCHIVE: " . $phyRef;
        } else {
            // DIGITAL
            $key = "doc_file_{$idx}";
            if (empty($_FILES[$key]) || !is_array($_FILES[$key])) {
                continue; 
            }

            $f = $_FILES[$key];
            if ($f['error'] !== UPLOAD_ERR_OK) throw new RuntimeException("Upload error at index {$idx}");

            $origName = basename($f['name']);
            $ext = strtolower(pathinfo($origName, PATHINFO_EXTENSION));
            $cleanName = preg_replace('/[^a-zA-Z0-9_\-\.]/', '_', pathinfo($origName, PATHINFO_FILENAME));
            
            // Name format: SLAS-DOC-#####_v1_Name.pdf
            $storedName = "{$docUid}_v1_{$cleanName}.{$ext}";
            $targetPath = $vaultBase . $storedName;
            
            // Web Relative Path
            $webPath = "/uploads/document_vault/SUPPLIERS/{$supplierId}/{$storedName}";

            if (!move_uploaded_file($f['tmp_name'], $targetPath)) {
                throw new RuntimeException("Failed to move file at index {$idx}");
            }

            $filePath = $webPath;
            $mime = $f['type'];
            $size = $f['size'];
        }

        // CORRECT BIND PARAM:
        // 1. s (docUid)
        // 2. s (supplierId)
        // 3. s (supplierName)
        // 4. s (docType)
        // 5. s (doc_ref - NULL)
        // 6. s (phys_location)
        // 7. i (version)
        // 8. s (origName)
        // 9. s (storedName)
        // 10. s (webPath)
        // 11. s (mime)
        // 12. i (size)
        // 13. i (userId)
        // 14. s (empId)
        // Total: 14 chars -> 'ssssssissssiis'
        
        $nullRef = null; 

        $vaultInsert->bind_param('ssssssissssiis', 
            $docUid, 
            $supplierId, 
            $supplierName,
            $docType,
            $nullRef, 
            $phyRef,
            $version,
            $origName,
            $storedName,
            $filePath,
            $mime,
            $size,
            $userId,
            $empId
        );

        if (!$vaultInsert->execute()) {
            throw new RuntimeException("DB Error saving doc index {$idx}: " . $vaultInsert->error);
        }
    }
    $vaultInsert->close();

    $conn->commit();
    out(true, ['supplier_id' => $supplierId]);

} catch (Throwable $e) {
    $conn->rollback();
    out(false, [
        'error'  => 'Save failed',
        'detail' => $e->getMessage()
    ], 500);
}