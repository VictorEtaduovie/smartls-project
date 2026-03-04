<?php
/**
 * api/vault_handler.php
 * v4.4 - Production Release
 * Integrity: High | Logic: Strict | Naming: User_Random6
 */
header('Content-Type: application/json');

// BUFFERING: Prevent "garbage text" in downloads
ob_start();

require_once __DIR__ . '/../includes/init.php'; 
require_once __DIR__ . '/../includes/role_guard.php';

// Clear buffer
ob_clean(); 

$userId   = $_SESSION['auth']['user_id'] ?? 0;
$empId    = $_SESSION['auth']['employee_id'] ?? '';
$role     = $_SESSION['auth']['role'] ?? 'USER';
$userName = $_SESSION['auth']['username'] ?? 'User';

if (!$userId) { 
    http_response_code(401); 
    echo json_encode(['error'=>'Unauthorized']); 
    exit; 
}

$conn = db();
$action = $_POST['action'] ?? $_GET['action'] ?? '';

try {
    switch($action) {
        // --- Core Fetching ---
        case 'fetch_tree':        fetchTree($conn); break;
        case 'fetch_content':     fetchFolderContent($conn, $role, $empId); break;
        
        // --- Compliance & Actions ---
        case 'fetch_missing':     fetchMissingEvidence($conn); break;
        case 'fetch_action_items': fetchActionItems($conn, $role, $empId); break; 
        case 'fetch_pr_lines':    fetchPRLines($conn); break; 

        // --- Operations ---
        case 'upload_wizard':     handleWizardUpload($conn, $empId, $userName); break;
        case 'validate_doc':      validateDocument($conn, $role, $userName); break;
        case 'delete_doc':        deleteDocument($conn, $role, $empId); break;
        
        // --- File Handling ---
        case 'view_file':         serveSecureFile($conn, $role, false); break;
        case 'download_file':     serveSecureFile($conn, $role, true); break;
        case 'fetch_history':     fetchAuditHistory($conn); break;
        
        // --- Reporting ---
        case 'fetch_kpis':        fetchLiveKPIs($conn); break;
        
        default: throw new Exception("Invalid Action");
    }
} catch (Exception $e) {
    http_response_code(400);
    echo json_encode(['status'=>'error', 'message'=>$e->getMessage()]);
}

// ------------------------------------------------------------------------------
// 1. REPOSITORY LOGIC
// ------------------------------------------------------------------------------

function fetchTree($conn) {
    $mode = $_GET['mode'] ?? 'OPS';
    $tree = [];
    if ($mode === 'OPS') {
        $sql = "SELECT DISTINCT ofm.file_ref, ofm.client_name 
                FROM operations_file_master ofm
                WHERE ofm.operations_status != 'NOT_AWARDED'
                ORDER BY ofm.file_ref DESC";
        $res = $conn->query($sql);
        while($row = $res->fetch_assoc()) {
            $tree[] = ['id' => $row['file_ref'], 'name' => $row['client_name'], 'type' => 'folder'];
        }
    } else {
        // Overhead Categories
        $folders = ['Legal', 'HR', 'Procurement', 'Finance', 'General', 'Facility'];
        foreach($folders as $f) $tree[] = ['id' => $f, 'name' => "$f Docs", 'type' => 'folder'];
    }
    echo json_encode(['status'=>'success', 'data'=>$tree]);
}

function fetchFolderContent($conn, $role, $empId) {
    $folder  = $_POST['folder'] ?? '';
    $context = $_POST['context'] ?? 'OPS';

    $sql = "SELECT * FROM document_vault_master 
            WHERE folder_ref = ? AND file_context = ? 
            ORDER BY uploaded_at DESC";
            
    $stmt = $conn->prepare($sql);
    $stmt->bind_param('ss', $folder, $context);
    $stmt->execute();
    $res = $stmt->get_result();
    
    $files = [];
    while($row = $res->fetch_assoc()) {
        $files[] = [
            'uuid'     => $row['doc_uuid'],
            'doc_id'   => str_pad($row['doc_id'], 4, '0', STR_PAD_LEFT),
            'filename' => $row['user_filename'],
            'type'     => $row['doc_type'],
            'status'   => $row['status'],
            'rejection_note' => $row['rejection_note'],
            'uploader' => $row['uploaded_by_name'],
            'is_mine'  => ($row['uploaded_by'] === $empId),
            'date'     => date('d M Y', strtotime($row['uploaded_at'])),
            'mime'     => $row['file_mime']
        ];
    }
    echo json_encode(['status'=>'success', 'data'=>$files]);
}

// ------------------------------------------------------------------------------
// 2. ACTION CENTER & COMPLIANCE
// ------------------------------------------------------------------------------

function fetchActionItems($conn, $role, $empId) {
    $canValidate = in_array($role, ['ADMIN','FINANCE','MANAGEMENT']);
    
    if ($canValidate) {
        // VALIDATORS: See ALL Pending files
        $sql = "SELECT * FROM document_vault_master WHERE status = 'PENDING' ORDER BY uploaded_at ASC";
        $stmt = $conn->prepare($sql);
    } else {
        // USERS: See ONLY their OWN Rejected files
        $sql = "SELECT * FROM document_vault_master WHERE status = 'REJECTED' AND uploaded_by = ? ORDER BY uploaded_at DESC";
        $stmt = $conn->prepare($sql);
        $stmt->bind_param('s', $empId);
    }
    
    $stmt->execute();
    $res = $stmt->get_result();
    $items = [];
    
    while($row = $res->fetch_assoc()) {
        $items[] = [
            'uuid'     => $row['doc_uuid'],
            'filename' => $row['user_filename'],
            'folder'   => $row['folder_ref'],
            'uploader' => $row['uploaded_by_name'],
            'status'   => $row['status'],
            'note'     => $row['rejection_note'],
            'date'     => date('d M Y', strtotime($row['uploaded_at'])),
            'mime'     => $row['file_mime']
        ];
    }
    echo json_encode(['status'=>'success', 'data'=>$items, 'role_view' => $canValidate ? 'VALIDATOR' : 'USER']);
}

function fetchPRLines($conn) {
    $fileRef = $_GET['file_ref'] ?? '';
    $context = $_GET['context'] ?? 'OPS';
    
    // FIX: Overhead PR Logic
    // If Context is OVH, fetch PRs where ops_file_ref is NULL
    
    if ($context === 'OVH') {

  $sql = "SELECT crl.line_id, crl.pr_id, crl.line_desc, crl.amount, crm.beneficiary
          FROM cash_request_lines crl
          JOIN cash_request_master crm ON crl.pr_id = crm.pr_id
          WHERE crm.ops_file_ref IS NULL
            AND crl.justification_required = 1
            AND crm.status IN ('VALIDATED','DISBURSED')
          ORDER BY crl.pr_id DESC";
  $stmt = $conn->prepare($sql);

} else {

  // context is OPS (else branch)
$fileRef = trim((string)($_GET['ops_file_ref'] ?? '')); // or whatever param you use

$sql = "
  SELECT
    ofm.operations_file_reference,
    ofm.operations_status
  FROM operations_file_master ofm
  WHERE ofm.operations_status IN (
    'OPEN',
    'IN_PROGRESS',
    'OPERATIONALLY_COMPLETED',
    'FINANCIALLY_PENDING'
  )
  ORDER BY ofm.operations_file_reference DESC
";

$params = [];
$types  = "";

// Only narrow to one file if fileRef is provided
if ($fileRef !== '') {
  $sql .= " AND ofm.operations_file_reference = ? ";
  $types .= "s";
  $params[] = $fileRef;
}

$sql .= " ORDER BY ofm.operations_file_reference DESC, crm.pr_id DESC ";

$stmt = $conn->prepare($sql);

if ($fileRef !== '') {
  $stmt->bind_param($types, ...$params);
}
}


    $stmt->execute();
    $res = $stmt->get_result();
    $lines = [];
    while($row = $res->fetch_assoc()) {
        // Strict Link Check (Exclude already linked lines)
        $chk = $conn->query("SELECT 1 FROM document_line_link WHERE line_id = {$row['line_id']} LIMIT 1");
        if ($chk->num_rows == 0) {
            $lines[] = $row;
        }
    }
    echo json_encode(['status'=>'success', 'data'=>$lines]);
}

function fetchMissingEvidence($conn) {
    // Logic: Justification Required AND Disbursed AND NOT in Junction Table
    $sql = "SELECT crl.pr_id, crl.line_id, crl.line_desc, crm.beneficiary, crm.created_by as requisitor, crm.ops_file_ref, crm.disbursed_time 
            FROM cash_request_lines crl
            JOIN cash_request_master crm ON crl.pr_id = crm.pr_id
            WHERE crl.justification_required = 1 
            AND crm.disbursed_total > 0
            AND crl.line_id NOT IN (SELECT line_id FROM document_line_link)";
            
    $res = $conn->query($sql);
    $missing = [];
    while($row = $res->fetch_assoc()) {
        $age = floor((time() - strtotime($row['disbursed_time'])) / 86400);
        $missing[] = [
            'unique_key' => $row['pr_id'] . '_' . $row['line_id'],
            'pr_id'      => $row['pr_id'],
            'line_desc'  => $row['line_desc'],
            'beneficiary'=> $row['beneficiary'],
            'requisitor' => $row['requisitor'],
            'file_ref'   => $row['ops_file_ref'] ?? 'Overhead',
            'debt_age'   => $age . ' Days',
            'is_overdue' => $age > 2
        ];
    }
    echo json_encode(['status'=>'success', 'data'=>$missing]);
}

// ------------------------------------------------------------------------------
// 3. UPLOAD WIZARD
// ------------------------------------------------------------------------------

function handleWizardUpload($conn, $empId, $uploaderName) {
    if (!isset($_FILES['file_0'])) throw new Exception("No files received");

    $folder  = $_POST['folder_ref'];
    $context = $_POST['context'];
    $docType = $_POST['doc_type']; // Contains "Other (Spec)" if applicable
    $physLoc = $_POST['phys_loc']; 
    $fileCount = (int)$_POST['file_count'];
    $linkedLines = isset($_POST['linked_lines']) ? explode(',', $_POST['linked_lines']) : [];

    $targetDir = __DIR__ . '/../../../assets/img-webp/vault/';
    if (!is_dir($targetDir)) mkdir($targetDir, 0755, true);

    $success = 0;

    for ($i = 0; $i < $fileCount; $i++) {
        if (!isset($_FILES["file_$i"])) continue;
        
        $file = $_FILES["file_$i"];
        // Description from user input in Step 3
        $desc = $_POST["desc_$i"] ?? $docType; 
        
        if ($file['error'] !== UPLOAD_ERR_OK) continue;

        // NEW NAMING LOGIC: UserFilename_Random6.ext
        $ext = pathinfo($file['name'], PATHINFO_EXTENSION);
        $cleanName = pathinfo($file['name'], PATHINFO_FILENAME);
        // Remove non-alphanumeric chars from filename for safety, preserve spaces as underscores
        $cleanName = preg_replace('/[^a-zA-Z0-9_\-]/', '_', $cleanName);
        
        // Random 6 digits
        $randomCode = random_int(100000, 999999);
        $storageName = $cleanName . '_' . $randomCode . '.' . $ext;
        
        $uuid = bin2hex(random_bytes(16));

        if (move_uploaded_file($file['tmp_name'], $targetDir . $storageName)) {
            
            $sql = "INSERT INTO document_vault_master 
(doc_uuid, file_context, folder_ref, doc_type, user_filename, description, storage_path, file_mime, file_size, physical_location, uploaded_by, uploaded_by_name)
VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)";

                   
            $stmt = $conn->prepare($sql);
            $mime = $file['type'];
            
            // user_filename is what user sees. storage_path is what system uses.
            $size = (int)$file['size'];

$stmt->bind_param(
    'ssssssssisss',
    $uuid,
    $context,
    $folder,
    $docType,
    $file['name'],
    $desc,
    $storageName,
    $mime,
    $size,
    $physLoc,
    $empId,
    $uploaderName
);

            
            if ($stmt->execute()) {
                $success++;
                // Strict Linking
                if (!empty($linkedLines)) {
                    $linkSql = "INSERT INTO document_line_link (doc_uuid, line_id) VALUES (?, ?)";
                    $linkStmt = $conn->prepare($linkSql);
                    foreach($linkedLines as $lineId) {
                        if(trim($lineId) === '') continue;
                        $lid = (int)$lineId;
                        $linkStmt->bind_param('si', $uuid, $lid);
                        $linkStmt->execute();
                    }
                }
            }
        }
    }
    echo json_encode(['status'=>'success', 'count'=>$success]);
}

// ------------------------------------------------------------------------------
// 4. VALIDATION, DELETION, HISTORY
// ------------------------------------------------------------------------------

function validateDocument($conn, $role, $adminName) {
    if (!in_array($role, ['ADMIN','FINANCE','MANAGEMENT'])) throw new Exception("Access Denied");
    
    $uuid = $_POST['uuid'];
    $action = $_POST['valid_action'];
    $note = $_POST['note'] ?? '';
    $status = ($action === 'VERIFY') ? 'VERIFIED' : 'REJECTED';
    
    // Audit Log Append
    $sqlGet = "SELECT audit_log FROM document_vault_master WHERE doc_uuid = ?";
    $stmt = $conn->prepare($sqlGet);
    $stmt->bind_param('s', $uuid);
    $stmt->execute();
    $row = $stmt->get_result()->fetch_assoc();
    
    $logArr = $row['audit_log'] ? json_decode($row['audit_log'], true) : [];
    if (!is_array($logArr)) $logArr = [];
    
    $logArr[] = [
        'action' => $status,
        'by' => $adminName,
        'role' => $role,
        'note' => $note,
        'time' => date('Y-m-d H:i:s')
    ];
    
    $newLogJson = json_encode($logArr);
    
    $sql = "UPDATE document_vault_master SET status = ?, rejection_note = ?, audit_log = ? WHERE doc_uuid = ?";
    $stmt = $conn->prepare($sql);
    $stmt->bind_param('ssss', $status, $note, $newLogJson, $uuid);
    $stmt->execute();
    
    echo json_encode(['status'=>'success']);
}

function deleteDocument($conn, $role, $empId) {
    $uuid = $_POST['uuid'];
    
    $sql = "SELECT uploaded_by, status, storage_path FROM document_vault_master WHERE doc_uuid = ?";
    $stmt = $conn->prepare($sql);
    $stmt->bind_param('s', $uuid);
    $stmt->execute();
    $row = $stmt->get_result()->fetch_assoc();
    
    if (!$row) throw new Exception("File not found");
    
    $isOwner = ($row['uploaded_by'] === $empId);
    $canDelete = ($isOwner && in_array($row['status'], ['PENDING', 'REJECTED'])) || in_array($role, ['ADMIN']);
    
    if (!$canDelete) throw new Exception("Cannot delete this file.");
    
    $path = __DIR__ . '/../../../assets/img-webp/vault/' . $row['storage_path'];
    if (file_exists($path)) unlink($path);
    
    $conn->query("DELETE FROM document_line_link WHERE doc_uuid = '$uuid'");
    $conn->query("DELETE FROM document_vault_master WHERE doc_uuid = '$uuid'");
    
    echo json_encode(['status'=>'success']);
}

function fetchAuditHistory($conn) {
    $uuid = $_GET['uuid'] ?? '';
    $sql = "SELECT audit_log FROM document_vault_master WHERE doc_uuid = ?";
    $stmt = $conn->prepare($sql);
    $stmt->bind_param('s', $uuid);
    $stmt->execute();
    $row = $stmt->get_result()->fetch_assoc();
    
    $logs = $row['audit_log'] ? json_decode($row['audit_log'], true) : [];
    echo json_encode(['status'=>'success', 'data'=>$logs]);
}

// ------------------------------------------------------------------------------
// 5. VIEWING & KPIs
// ------------------------------------------------------------------------------

function serveSecureFile($conn, $role, $isDownload) {
    if (!$role) die("Unauthorized"); 
    ob_clean(); 

    $uuid = $_GET['uuid'] ?? '';
    $sql = "SELECT storage_path, file_mime, user_filename FROM document_vault_master WHERE doc_uuid = ?";
    $stmt = $conn->prepare($sql);
    $stmt->bind_param('s', $uuid);
    $stmt->execute();
    $res = $stmt->get_result();
    
    if ($row = $res->fetch_assoc()) {
        $path = __DIR__ . '/../../../assets/img-webp/vault/' . $row['storage_path'];
        if (file_exists($path)) {
            header('Content-Type: ' . $row['file_mime']);
            header('Content-Length: ' . filesize($path));
            $disposition = $isDownload ? 'attachment' : 'inline';
            header('Content-Disposition: ' . $disposition . '; filename="' . $row['user_filename'] . '"');
            readfile($path);
            exit;
        }
    }
    http_response_code(404); echo "File Not Found";
}

function fetchLiveKPIs($conn) {
    $sqlTotal = "SELECT COUNT(*) as c FROM cash_request_lines WHERE justification_required = 1";
    $totalObligations = $conn->query($sqlTotal)->fetch_assoc()['c'];
    
    $sqlMissing = "SELECT COUNT(*) as c FROM cash_request_lines crl
                   JOIN cash_request_master crm ON crl.pr_id = crm.pr_id
                   WHERE crl.justification_required = 1 
                   AND crm.disbursed_total > 0
                   AND crl.line_id NOT IN (SELECT line_id FROM document_line_link)";
    $missingObligations = $conn->query($sqlMissing)->fetch_assoc()['c'];
    
    $sqlPending = "SELECT COUNT(*) as c FROM document_vault_master WHERE status = 'PENDING'";
    $pendingFiles = $conn->query($sqlPending)->fetch_assoc()['c'];
    
    $sqlTotalFiles = "SELECT COUNT(*) as c FROM document_vault_master";
    $totalFiles = $conn->query($sqlTotalFiles)->fetch_assoc()['c'];

    $compliance = ($totalObligations > 0) 
        ? round((($totalObligations - $missingObligations) / $totalObligations) * 100) 
        : 100;
        
    echo json_encode([
        'status'=>'success', 
        'kpis' => [
            'total' => $totalFiles, 
            'pending' => $pendingFiles, 
            'missing' => $missingObligations, 
            'compliance' => $compliance
        ]
    ]);
}
?>