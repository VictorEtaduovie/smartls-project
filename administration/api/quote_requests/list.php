<?php
declare(strict_types=1);

require_once __DIR__ . '/../../includes/init.php';
require_once __DIR__ . '/../../includes/role_guard.php';
require_role(['ADMIN','SALES','MANAGEMENT']);

header('Content-Type: application/json; charset=utf-8');

$conn = db();
$conn->set_charset('utf8mb4');

$q        = trim((string)($_GET['q'] ?? ''));
$status   = trim((string)($_GET['status'] ?? ''));
$category = trim((string)($_GET['category'] ?? ''));
$page     = max(1, (int)($_GET['page'] ?? 1));
$pageSize = min(50, max(5, (int)($_GET['pageSize'] ?? 10)));
$offset   = ($page - 1) * $pageSize;

$where  = "1=1";
$types  = "";
$params = [];

if ($q !== '') {
  $where .= " AND (
    qr.public_quote_ref LIKE CONCAT('%', ?, '%')
    OR qr.requester_name LIKE CONCAT('%', ?, '%')
    OR qr.requester_email LIKE CONCAT('%', ?, '%')
    OR qr.requester_company LIKE CONCAT('%', ?, '%')
    OR qr.origin_location LIKE CONCAT('%', ?, '%')
    OR qr.destination_location LIKE CONCAT('%', ?, '%')
    OR qr.cargo_description LIKE CONCAT('%', ?, '%')
  )";
  $types .= "sssssss";
  array_push($params, $q, $q, $q, $q, $q, $q, $q);
}

if ($status !== '') {
  $where .= " AND qr.status = ?";
  $types .= "s";
  $params[] = $status;
}

if ($category !== '') {
  $where .= " AND qr.service_category = ?";
  $types .= "s";
  $params[] = $category;
}

/* -----------------------------
   Count (quote_requests only)
------------------------------ */
$countSql  = "SELECT COUNT(*) AS c FROM quote_requests qr WHERE $where";
$countStmt = $conn->prepare($countSql);
if (!$countStmt) {
  http_response_code(500);
  echo json_encode(['ok' => false, 'error' => 'Prepare failed (count): ' . $conn->error]);
  exit;
}

if ($types) $countStmt->bind_param($types, ...$params);
$countStmt->execute();
$total = (int)($countStmt->get_result()->fetch_assoc()['c'] ?? 0);
$countStmt->close();

/* -----------------------------
   Data rows + latest attachment from quote_request_documents
   We select the newest QUOTE_ATTACHMENT per quote_request_id
------------------------------ */
$sql = "
  SELECT
    qr.quote_request_id,
    qr.public_quote_ref,
    qr.intake_channel,
    qr.requester_name,
    qr.requester_email,
    qr.requester_company,
    qr.service_category,
    qr.service_type,
    qr.origin_location,
    qr.destination_location,
    qr.warehouse_location,
    qr.estimated_weight,
    qr.status,
    qr.submission_datetime,
    qr.converted_opportunity_id,

    -- latest attachment (if any)
    d.id AS document_id,
    d.original_name AS attachment_original_name,
    d.stored_name   AS attachment_stored_name,
    d.stored_path   AS attachment_stored_path,
    d.mime_type     AS attachment_mime_type,
    d.file_size_bytes AS attachment_file_size_bytes,
    d.uploaded_at   AS attachment_uploaded_at

  FROM quote_requests qr

  LEFT JOIN quote_request_documents d
    ON d.quote_request_id = qr.quote_request_id
   AND d.document_type = 'QUOTE_ATTACHMENT'
   AND d.uploaded_at = (
      SELECT MAX(d2.uploaded_at)
      FROM quote_request_documents d2
      WHERE d2.quote_request_id = qr.quote_request_id
        AND d2.document_type = 'QUOTE_ATTACHMENT'
   )

  WHERE $where
  ORDER BY qr.submission_datetime DESC
  LIMIT ? OFFSET ?
";

$stmt = $conn->prepare($sql);
if (!$stmt) {
  http_response_code(500);
  echo json_encode(['ok' => false, 'error' => 'Prepare failed (list): ' . $conn->error]);
  exit;
}

$types2   = $types . "ii";
$params2  = $params;
$params2[] = $pageSize;
$params2[] = $offset;

$stmt->bind_param($types2, ...$params2);
$stmt->execute();
$rows = $stmt->get_result()->fetch_all(MYSQLI_ASSOC);
$stmt->close();

/* -----------------------------
   attachment_url: use download endpoint (recommended)
------------------------------ */
foreach ($rows as &$r) {
  $docId = (int)($r['document_id'] ?? 0);
  $r['attachment_url'] = $docId > 0
    ? ("api/admin/quote-requests/download-document.php?document_id=" . $docId)
    : null;
}
unset($r);

echo json_encode([
  'ok'       => true,
  'page'     => $page,
  'pageSize' => $pageSize,
  'total'    => $total,
  'rows'     => $rows
], JSON_UNESCAPED_SLASHES);
exit;
