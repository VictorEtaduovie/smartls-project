<?php
declare(strict_types=1);

require_once __DIR__ . '/../../includes/init.php';
require_once __DIR__ . '/../../includes/role_guard.php';
require_once __DIR__ . '/_util.php';

require_role(['ADMIN','MANAGEMENT','OPERATIONS','FINANCE','SALES']);

$conn = db();

$q = trim((string)($_GET['q'] ?? ''));
$limit = min(50, max(5, (int)($_GET['limit'] ?? 25)));

$where = "em.status='ACTIVE' AND FIND_IN_SET('VALIDATOR', em.system_authority)";
$types = "";
$params = [];

if ($q !== '') {
  $where .= " AND (em.employee_id LIKE CONCAT('%', ?, '%') OR em.full_name LIKE CONCAT('%', ?, '%'))";
  $types .= "ss";
  $params[] = $q;
  $params[] = $q;
}

$sql = "
  SELECT
    em.employee_id,
    em.full_name,
    em.department,
    em.job_title
  FROM employee_master em
  WHERE {$where}
  ORDER BY em.department ASC, em.full_name ASC
  LIMIT {$limit}
";

$stmt = $conn->prepare($sql);
if ($types !== '') $stmt->bind_param($types, ...$params);
$stmt->execute();
$rows = $stmt->get_result()->fetch_all(MYSQLI_ASSOC);

$items = array_map(fn($r) => [
  'employee_id' => $r['employee_id'],
  'full_name' => $r['full_name'],
  'department' => $r['department'],
  'job_title' => $r['job_title'],
], $rows);

json_out(['ok' => true, 'items' => $items]);
