<?php
declare(strict_types=1);

require_once __DIR__ . '/../../includes/init.php';
require_once __DIR__ . '/../../includes/role_guard.php';

require_role(['ADMIN','MANAGEMENT','SALES','FINANCE','OPERATIONS']);
header('Content-Type: application/json; charset=utf-8');

$conn = db();
mysqli_report(MYSQLI_REPORT_ERROR | MYSQLI_REPORT_STRICT);

$q = trim((string)($_GET['q'] ?? ''));
$status = strtoupper(trim((string)($_GET['status'] ?? '')));
$limit = (int)($_GET['limit'] ?? 200);
if ($limit < 1 || $limit > 500) $limit = 200;

$where = "1=1";
$params = [];
$types = "";

if ($status !== '' && $status !== 'ALL') {
  $where .= " AND mps.status = ?";
  $types .= "s";
  $params[] = $status;
}

if ($q !== '') {
  $where .= " AND (
    mps.simulation_ref LIKE CONCAT('%', ?, '%')
    OR COALESCE(mps.costing_ref,'') LIKE CONCAT('%', ?, '%')
    OR COALESCE(mps.operations_file_reference,'') LIKE CONCAT('%', ?, '%')
    OR COALESCE(mps.client_name_cached,'') LIKE CONCAT('%', ?, '%')
  )";
  $types .= "ssss";
  array_push($params, $q, $q, $q, $q);
}

$sql = "
  SELECT
    mps.id,
    mps.simulation_ref,
    mps.status,
    mps.costing_id,
    mps.costing_ref,
    mps.operations_file_reference,
    mps.client_id,
    mps.client_name_cached,
    mps.total_sell_ttc,
    mps.margin_amount,
    mps.margin_percent,
    mps.quote_ref,
    mps.created_at,
    mps.updated_at
  FROM marginpricing_simulations mps
  WHERE $where
  ORDER BY mps.updated_at DESC
  LIMIT $limit
";

$stmt = $conn->prepare($sql);
if ($types !== "") $stmt->bind_param($types, ...$params);
$stmt->execute();

$items = [];
$res = $stmt->get_result();
while ($row = $res->fetch_assoc()) $items[] = $row;

echo json_encode(['ok'=>true,'items'=>$items], JSON_UNESCAPED_UNICODE);
