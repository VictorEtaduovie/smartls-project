<?php
declare(strict_types=1);

// Document upload handler for OPS context
// - Portable mysqli usage (no get_result())
// - Safer NULL handling, charset set, stmt close/free
// - Removes uploaded file on DB failure
// - FIXED: bind_param types string now matches param count and types

require_once __DIR__ . '/../../includes/init.php';
require_once __DIR__ . '/../../includes/role_guard.php';
require_role(['ADMIN', 'SALES', 'MANAGEMENT', 'OPERATIONS', 'FINANCE']);

if (session_status() === PHP_SESSION_NONE) session_start();

header('Content-Type: application/json; charset=utf-8');
mysqli_report(MYSQLI_REPORT_ERROR | MYSQLI_REPORT_STRICT);

function out(bool $ok, array $extra = [], int $code = 200): void {
  http_response_code($code);
  echo json_encode(array_merge(['ok' => $ok], $extra));
  exit;
}

function safe_basename(string $name): string {
  $name = trim($name);
  $name = str_replace(["\0", "\r", "\n"], '', $name);
  $name = basename($name);
  $name = preg_replace('/[^A-Za-z0-9.\-_ ]+/', '_', $name);
  if ($name === '' || $name === '.' || $name === '..') $name = 'file';
  return $name;
}

function ensure_dir(string $path): void {
  if (is_dir($path)) return;
  if (!mkdir($path, 0775, true) && !is_dir($path)) {
    out(false, ['error' => 'Could not create upload directory'], 500);
  }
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

function enum_in(array $allowed, ?string $val, string $field, string $default): string {
  $v = strtoupper(trim((string)($val ?? '')));
  if ($v === '') return $default;
  if (!in_array($v, $allowed, true)) out(false, ['error' => "Invalid {$field}"], 422);
  return $v;
}

const MAX_BYTES = 5_000_000; // 5MB
$allowedExt  = ['pdf', 'png', 'jpg', 'jpeg'];
$allowedMime = ['application/pdf', 'image/png', 'image/jpeg'];

try {
  $sessionUserId = (int)($_SESSION['auth']['user_id'] ?? 0);
  $employeeId    = norm_str($_SESSION['auth']['employee_id'] ?? null); // nullable in table
  if ($sessionUserId <= 0) out(false, ['error' => 'Unauthenticated'], 401);

  $opsRef = require_str($_POST['ref'] ?? null, 'ref');

  $context = 'OPS';
  $docType = enum_in(
    ['INVOICE','RECEIPT','BL','POD','CUSTOMS','OTHER'],
    $_POST['doc_type'] ?? null,
    'doc_type',
    'OTHER'
  );

  $docRef           = norm_str($_POST['doc_ref'] ?? null);
  $physLocation     = norm_str($_POST['phys_location'] ?? null);
  $linkedRequestRef = norm_str($_POST['linked_request_ref'] ?? null);

  if (!isset($_FILES['file']) || !is_array($_FILES['file'])) {
    out(false, ['error' => 'Missing file'], 422);
  }

  $f = $_FILES['file'];
  if (($f['error'] ?? UPLOAD_ERR_NO_FILE) !== UPLOAD_ERR_OK) {
    out(false, ['error' => 'Upload error code: ' . (string)($f['error'] ?? 'unknown')], 400);
  }

  $size = (int)($f['size'] ?? 0);
  if ($size <= 0) out(false, ['error' => 'Empty file'], 400);
  if ($size > MAX_BYTES) out(false, ['error' => 'File too large. Max 5MB'], 413);

  $tmpPath = (string)($f['tmp_name'] ?? '');
  if ($tmpPath === '' || !is_uploaded_file($tmpPath)) out(false, ['error' => 'Invalid upload'], 400);

  $origName = safe_basename((string)($f['name'] ?? 'file'));
  $ext = strtolower(pathinfo($origName, PATHINFO_EXTENSION));
  if ($ext === '' || !in_array($ext, $allowedExt, true)) {
    out(false, ['error' => 'Invalid file type. Allowed: PDF, PNG, JPG'], 422);
  }

  $finfo = new finfo(FILEINFO_MIME_TYPE);
  $mime = (string)$finfo->file($tmpPath);
  if (!in_array($mime, $allowedMime, true)) {
    out(false, ['error' => 'Invalid MIME type'], 422);
  }

  $conn = db();
  @$conn->set_charset('utf8mb4');

  // 1) Ensure operations file exists (portable - no get_result)
  $chk = $conn->prepare("SELECT 1 FROM operations_file_master WHERE operations_file_reference = ? LIMIT 1");
  if (!$chk) throw new RuntimeException('Prepare failed: ' . $conn->error);
  $chk->bind_param('s', $opsRef);
  $chk->execute();
  $chk->store_result();
  if ($chk->num_rows === 0) {
    $chk->close();
    out(false, ['error' => 'operations_file_reference not found'], 404);
  }
  $chk->close();

  // 2) Compute next version_no for this OPS doc “group" using portable methods
  $sqlV = "
    SELECT COALESCE(MAX(version_no), 0) AS v
    FROM document_vault
    WHERE context = 'OPS'
      AND operations_file_reference = ?
      AND doc_type = ?
      AND ( (doc_ref IS NULL AND ? IS NULL) OR doc_ref = ? )
  ";
  $stV = $conn->prepare($sqlV);
  if (!$stV) throw new RuntimeException('Prepare failed: ' . $conn->error);

  $stV->bind_param('ssss', $opsRef, $docType, $docRef, $docRef);
  $stV->execute();
  $stV->store_result();
  $v = 0;
  $stV->bind_result($v);
  $stV->fetch();
  $stV->close();
  $nextVersion = (int)($v ?? 0) + 1;

  // 3) Store file on disk
  $baseDir = realpath(__DIR__ . '/../../') ?: (__DIR__ . '/../../');
  $uploadRoot = $baseDir . '/uploads/document_vault';

  ensure_dir($uploadRoot);
  $ctxDir = $uploadRoot . '/OPS';
  ensure_dir($ctxDir);

  $safeRef = preg_replace('/[^A-Za-z0-9\-_]+/', '_', $opsRef);
  $refDir = $ctxDir . '/' . $safeRef;
  ensure_dir($refDir);

  $docUid = 'DV' . bin2hex(random_bytes(12));
  $storedFilename = $docUid . '_v' . $nextVersion . '.' . $ext;
  $storedPath = $refDir . '/' . $storedFilename;
  $relativePath = 'uploads/document_vault/OPS/' . $safeRef . '/' . $storedFilename;

  if (!move_uploaded_file($tmpPath, $storedPath)) {
    out(false, ['error' => 'Could not store uploaded file'], 500);
  }

  // 4) Insert document_vault row (if it fails, remove file)
  $sqlIns = "
    INSERT INTO document_vault
      (doc_uid, context, operations_file_reference,
       doc_type, doc_ref, linked_request_ref, phys_location,
       status, version_no,
       original_filename, stored_filename, stored_path, mime_type, file_size,
       created_by_user_id, created_by_employee_id, created_at)
    VALUES
      (?, 'OPS', ?,
       ?, ?, ?, ?,
       'PENDING', ?,
       ?, ?, ?, ?, ?,
       ?, ?, NOW())
  ";

  $stmt = $conn->prepare($sqlIns);
  if (!$stmt) {
    @unlink($storedPath);
    throw new RuntimeException('Prepare failed: ' . $conn->error);
  }

  $docUidVar      = $docUid;
  $opsRefVar2     = $opsRef;
  $docTypeVar2    = $docType;
  $docRefVar      = $docRef;
  $linkedVar      = $linkedRequestRef;
  $physVar        = $physLocation;
  $verVar         = $nextVersion;

  $origVar        = $origName;
  $storedVar      = $storedFilename;
  $pathVar        = $relativePath;
  $mimeVar        = $mime;
  $sizeVar        = $size;

  $createdUserVar = $sessionUserId;
  $createdEmpVar  = $employeeId;

  // FIXED: 14 params exactly; ints are version_no, file_size, created_by_user_id
  $types = 'ssssssissssiis';


  $stmt->bind_param(
    $types,
    $docUidVar,
    $opsRefVar2,
    $docTypeVar2,
    $docRefVar,
    $linkedVar,
    $physVar,
    $verVar,
    $origVar,
    $storedVar,
    $pathVar,
    $mimeVar,
    $sizeVar,
    $createdUserVar,
    $createdEmpVar
  );

  $stmt->execute();
  $stmt->close();

  out(true, [
    'file' => [
      'doc_uid'        => $docUid,
      'context'        => 'OPS',
      'operations_file_reference' => $opsRef,
      'doc_type'       => $docType,
      'doc_ref'        => $docRef,
      
      'stored_name'    => $storedFilename,
      'stored_path'    => $relativePath,
     
      'size_bytes'     => $size
    ]
  ]);

} catch (Throwable $e) {
  if (isset($storedPath) && is_file($storedPath)) {
    @unlink($storedPath);
  }

  error_log('document_vault_upload error: ' . $e->getMessage() . "\n" . $e->getTraceAsString());
  out(false, ['error' => 'Server error'], 500);
}
