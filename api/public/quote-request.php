<?php
declare(strict_types=1);

header('Content-Type: application/json; charset=utf-8');

function respond(int $code, array $payload): void {
  http_response_code($code);
  echo json_encode($payload, JSON_UNESCAPED_SLASHES);
  exit;
}

require_once __DIR__ . '/../config/db.php'; // db() -> mysqli

if (!function_exists('uuid_v4')) {
  function uuid_v4(): string {
    $data = random_bytes(16);
    $data[6] = chr((ord($data[6]) & 0x0f) | 0x40);
    $data[8] = chr((ord($data[8]) & 0x3f) | 0x80);
    return vsprintf('%s%s-%s-%s-%s-%s%s%s', str_split(bin2hex($data), 4));
  }
}

function post_str(string $k, int $max = 500, bool $required = false): ?string {
  $v = isset($_POST[$k]) ? trim((string)$_POST[$k]) : '';
  if ($required && $v === '') return null;
  if ($v === '') return null;
  if (mb_strlen($v) > $max) $v = mb_substr($v, 0, $max);
  return $v;
}

function post_num(string $k): ?float {
  if (!isset($_POST[$k])) return null;
  $raw = trim((string)$_POST[$k]);
  if ($raw === '') return null;
  if (!is_numeric($raw)) return null;
  return (float)$raw;
}

function normalize_service(string $service): array {
  $service = strtolower(trim($service));
  switch ($service) {
    case 'air':       return ['FREIGHT', 'AIR'];
    case 'sea':       return ['FREIGHT', 'SEA'];
    case 'land':      return ['FREIGHT', 'LAND'];
    case 'warehouse': return ['WAREHOUSING', 'STORAGE'];
    default:          return ['FREIGHT', 'AIR'];
  }
}

function generate_public_ref(mysqli $conn): string {
  // Example: SLAS-RFQ-20260106-000001
  $today = (new DateTime('now'))->format('Y-m-d');
  $ymd   = (new DateTime('now'))->format('Ymd');

  $conn->begin_transaction();
  try {
    $sql = "INSERT INTO quote_public_ref_counter (ref_date, last_seq)
            VALUES (?, 0)
            ON DUPLICATE KEY UPDATE last_seq = last_seq";
    $stmt = $conn->prepare($sql);
    $stmt->bind_param("s", $today);
    $stmt->execute();
    $stmt->close();

    $sql2 = "SELECT last_seq FROM quote_public_ref_counter WHERE ref_date = ? FOR UPDATE";
    $stmt2 = $conn->prepare($sql2);
    $stmt2->bind_param("s", $today);
    $stmt2->execute();
    $stmt2->bind_result($lastSeq);
    $stmt2->fetch();
    $stmt2->close();

    $next = (int)$lastSeq + 1;

    $sql3 = "UPDATE quote_public_ref_counter SET last_seq = ? WHERE ref_date = ?";
    $stmt3 = $conn->prepare($sql3);
    $stmt3->bind_param("is", $next, $today);
    $stmt3->execute();
    $stmt3->close();

    $conn->commit();
    return sprintf("SLAS-RFQ-%s-%06d", $ymd, $next);
  } catch (Throwable $e) {
    $conn->rollback();
    throw $e;
  }
}

function move_uploaded_quote_file(array $file): array {
  if (!isset($file['error']) || is_array($file['error'])) {
    throw new RuntimeException('Invalid file upload.');
  }

  if ($file['error'] !== UPLOAD_ERR_OK) {
    throw new RuntimeException('Upload failed with code: ' . $file['error']);
  }

  $maxBytes = 10 * 1024 * 1024; // 10MB
  if ((int)$file['size'] > $maxBytes) {
    throw new RuntimeException('File too large (max 10MB).');
  }

  $finfo = new finfo(FILEINFO_MIME_TYPE);
  $mime = (string)$finfo->file($file['tmp_name']);

  $allowed = [
    'application/pdf' => 'pdf',
    'image/jpeg'      => 'jpg',
    'image/png'       => 'png',
  ];

  if (!isset($allowed[$mime])) {
    throw new RuntimeException('Unsupported file type.');
  }

  $origName = trim((string)$file['name']);
  $ext = $allowed[$mime];

  $dt = new DateTime('now');
  $relDir = '/uploads/';


  $projectRoot = realpath(__DIR__); // current file directory (project root)
if ($projectRoot === false) {
  throw new RuntimeException('Cannot resolve project root.');
}

$absDir = $projectRoot . '/../../administration' . $relDir;

  if ($absDir === '' || $absDir === $relDir) {
    throw new RuntimeException('DOCUMENT_ROOT not set; cannot store upload safely.');
  }

  if (!is_dir($absDir) && !mkdir($absDir, 0775, true)) {
    throw new RuntimeException('Could not create upload directory.');
  }

  $storedName = 'qr_' . bin2hex(random_bytes(16)) . '.' . $ext;
  $absPath = $absDir . $storedName;

  if (!move_uploaded_file($file['tmp_name'], $absPath)) {
    throw new RuntimeException('Failed to move uploaded file.');
  }

  return [
    'original_name' => $origName,
    'stored_name'   => $storedName,
    'stored_path'   => $relDir . $storedName, // relative path for DB
    'mime_type'     => $mime,
    'file_size'     => (int)$file['size'],
    'uploaded_at'   => (new DateTime('now'))->format('Y-m-d H:i:s'),
    'abs_path'      => $absPath, // used for cleanup on rollback
  ];
}

// Only POST
if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
  respond(405, ['success' => false, 'error' => 'Method not allowed']);
}

$conn = db();
$conn->set_charset('utf8mb4');

$uploadedAbsPath = null;

try {
  // ----- Extract / validate -----
  $serviceRaw = post_str('service', 50, true);
  if ($serviceRaw === null) respond(422, ['success' => false, 'error' => 'Service is required']);

  [$serviceCategory, $serviceType] = normalize_service($serviceRaw);

  $origin = post_str('origin_location', 150);
  $dest   = post_str('destination_location', 150);

  $whLoc  = post_str('warehouse_location', 150);
  $whDur  = post_str('warehouse_duration', 50) ?? 'UNKNOWN';

  $projectFlag = (int)(isset($_POST['project_cargo_flag']) ? (int)$_POST['project_cargo_flag'] : 0);
  $estimatedWeight = post_num('estimated_weight'); // nullable
  $cargoDesc = post_str('cargo_description', 10000);
  $notes = post_str('additional_notes', 10000);

  $requesterName    = post_str('requester_name', 150, true);
  $requesterEmail   = post_str('requester_email', 150, true);
  $requesterPhone   = post_str('requester_phone', 80, true);
  $requesterCompany = post_str('requester_company', 150);

  if ($requesterName === null || $requesterEmail === null || $requesterPhone === null) {
    respond(422, ['success' => false, 'error' => 'Name, email and phone are required']);
  }
  if (!filter_var($requesterEmail, FILTER_VALIDATE_EMAIL)) {
    respond(422, ['success' => false, 'error' => 'Invalid email address']);
  }

  // Route validation
  if ($serviceRaw === 'warehouse') {
    if ($whLoc === null) respond(422, ['success' => false, 'error' => 'Warehouse location required']);
  } else {
    if ($origin === null || $dest === null) {
      respond(422, ['success' => false, 'error' => 'Origin and destination required']);
    }
  }

  // Attachment required
  if (!isset($_FILES['attachment'])) {
    respond(422, ['success' => false, 'error' => 'Attachment is required']);
  }

  // ----- IDs + timestamps -----
  $quoteRequestId = uuid_v4();
  $publicRef = generate_public_ref($conn);

  $intakeChannel = 'SMART_QUOTE';
  $status = 'RECEIVED';

  $convertedOppId = null;
  $createdByEmp = null;
  $updatedByEmp = null;

  $now = (new DateTime('now'))->format('Y-m-d H:i:s');

  // IMPORTANT: bind decimals as strings (or null)
  $estimatedWeightStr = (isset($_POST['estimated_weight']) && trim((string)$_POST['estimated_weight']) !== '')
    ? trim((string)$_POST['estimated_weight'])
    : null;

  $estimatedValueXafStr = null; // not provided by your frontend currently
  $projectFlagStr = (string)$projectFlag;

  // ----- Upload file first -----
  $fileMeta = move_uploaded_quote_file($_FILES['attachment']);
  $uploadedAbsPath = $fileMeta['abs_path'];

  // ----- Transaction: insert quote request + insert document row -----
  $conn->begin_transaction();

  // 1) Insert quote request (your existing approach, unchanged)
  $sql = "
    INSERT INTO quote_requests (
      quote_request_id,
      public_quote_ref,
      intake_channel,
      requester_name,
      requester_company,
      requester_email,
      requester_phone,
      service_category,
      service_type,
      origin_location,
      destination_location,
      warehouse_location,
      warehouse_duration,
      estimated_weight,
      estimated_value_xaf,
      project_cargo_flag,
      cargo_description,
      additional_notes,
      status,
      converted_opportunity_id,
      submission_datetime,
      updated_at,
      created_by_employee_id,
      updated_by_employee_id
    ) VALUES (
      ?,?,?,?,?,?,?,?,?,?,
      ?,?,?,?,?,?,?,?,?,?,
      ?,?,?,?
    )
  ";

  $stmt = $conn->prepare($sql);
  if (!$stmt) throw new RuntimeException('Prepare failed: ' . $conn->error);

  // 24 placeholders above
  $types = str_repeat('s', 24);

  $stmt->bind_param(
    $types,
    $quoteRequestId,       // 1
    $publicRef,            // 2
    $intakeChannel,        // 3
    $requesterName,        // 4
    $requesterCompany,     // 5
    $requesterEmail,       // 6
    $requesterPhone,       // 7
    $serviceCategory,      // 8
    $serviceType,          // 9
    $origin,               // 10

    $dest,                 // 11
    $whLoc,                // 12
    $whDur,                // 13
    $estimatedWeightStr,   // 14
    $estimatedValueXafStr, // 15
    $projectFlagStr,       // 16
    $cargoDesc,            // 17
    $notes,                // 18
    $status,               // 19
    $convertedOppId,       // 20

    $now,                  // 21
    $now,                  // 22
    $createdByEmp,         // 23
    $updatedByEmp          // 24
  );

  if (!$stmt->execute()) {
    throw new RuntimeException('Insert quote request failed: ' . $stmt->error);
  }
  $stmt->close();

  // 2) Insert document row into quote_request_documents
  $docType = 'QUOTE_ATTACHMENT';
  $ip = trim((string)($_SERVER['REMOTE_ADDR'] ?? '')) ?: null;
  $ua = trim((string)($_SERVER['HTTP_USER_AGENT'] ?? '')) ?: null;
  if ($ua !== null && mb_strlen($ua) > 255) $ua = mb_substr($ua, 0, 255);

  $sqlDoc = "
    INSERT INTO quote_request_documents (
      quote_request_id,
      document_type,
      original_name,
      stored_name,
      stored_path,
      mime_type,
      file_size_bytes,
      uploaded_at,
      uploaded_ip,
      user_agent
    ) VALUES (?,?,?,?,?,?,?,?,?,?)
  ";

  $stmtD = $conn->prepare($sqlDoc);
  if (!$stmtD) throw new RuntimeException('Prepare doc insert failed: ' . $conn->error);

  $fileSizeBytesStr = (string)$fileMeta['file_size'];

  $stmtD->bind_param(
    'ssssssssss',
    $quoteRequestId,
    $docType,
    $fileMeta['original_name'],
    $fileMeta['stored_name'],
    $fileMeta['stored_path'],
    $fileMeta['mime_type'],
    $fileSizeBytesStr,
    $fileMeta['uploaded_at'],
    $ip,
    $ua
  );

  if (!$stmtD->execute()) {
    throw new RuntimeException('Insert document failed: ' . $stmtD->error);
  }
  $stmtD->close();

  $conn->commit();

  respond(201, [
    'success' => true,
    'public_quote_ref' => $publicRef
  ]);

} catch (Throwable $e) {
  // rollback if active
  if ($conn && $conn->errno === 0) {
    // no-op
  }
  if ($conn) {
    try { $conn->rollback(); } catch (Throwable $ignore) {}
  }

  // cleanup uploaded file if we already moved it
  if ($uploadedAbsPath && is_file($uploadedAbsPath)) {
    @unlink($uploadedAbsPath);
  }

  respond(500, ['success' => false, 'error' => $e->getMessage()]);
}
