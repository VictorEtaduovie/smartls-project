<?php
declare(strict_types=1);

require_once __DIR__ . '/../../includes/init.php';
require_once __DIR__ . '/../../includes/role_guard.php';
require_once __DIR__ . '/_util.php';

require_role(['ADMIN','MANAGEMENT','OPERATIONS','FINANCE','SALES']);

$conn = db();

$q = trim((string)($_GET['q'] ?? ''));
$status = trim((string)($_GET['status'] ?? ''));
$page = max(1, (int)($_GET['page'] ?? 1));
$pageSize = min(50, max(5, (int)($_GET['pageSize'] ?? 10)));
$offset = ($page - 1) * $pageSize;

$where = "1=1";
$types = "";
$params = [];

if ($q !== '') {
  $where .= " AND (
    cm.costing_ref LIKE CONCAT('%', ?, '%')
    OR cm.operations_file_reference LIKE CONCAT('%', ?, '%')
    OR cm.client_name_cached LIKE CONCAT('%', ?, '%')
  )";
  $types .= "sss";
  $params[] = $q; $params[] = $q; $params[] = $q;
}

if ($status !== '' && $status !== 'ALL') {
  $where .= " AND cm.status = ?";
  $types .= "s";
  $params[] = $status;
}

$countSql = "SELECT COUNT(*) AS c FROM costing_master cm WHERE {$where}";
$stmt = $conn->prepare($countSql);
if ($types !== '') $stmt->bind_param($types, ...$params);
$stmt->execute();
$total = (int)($stmt->get_result()->fetch_assoc()['c'] ?? 0);

$sql = "
  SELECT
    cm.costing_id,
    cm.costing_ref,
    cm.costing_date,
    cm.operations_file_reference,
    cm.client_id,
    cm.client_name_cached,
    cm.currency,
    cm.total_ttc,
    cm.status,
    cm.created_at
  FROM costing_master cm
  WHERE {$where}
  ORDER BY cm.created_at DESC
  LIMIT ? OFFSET ?
";
$types2 = $types . "ii";
$params2 = array_merge($params, [$pageSize, $offset]);

$stmt = $conn->prepare($sql);
$stmt->bind_param($types2, ...$params2);
$stmt->execute();
$items = $stmt->get_result()->fetch_all(MYSQLI_ASSOC);

json_out([
  'ok' => true,
  'items' => $items,
  'page' => $page,
  'pageSize' => $pageSize,
  'total' => $total,
  'totalPages' => (int)ceil($total / $pageSize),
]);
