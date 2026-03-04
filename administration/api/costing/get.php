<?php
declare(strict_types=1);

require_once __DIR__ . '/../../includes/init.php';
require_once __DIR__ . '/../../includes/role_guard.php';
require_once __DIR__ . '/_util.php';

require_role(['ADMIN','MANAGEMENT','OPERATIONS','FINANCE','SALES']);

$conn = db();
$id = norm_str($_GET['id'] ?? null);
$ref = norm_str($_GET['ref'] ?? null);

if (!$id && !$ref) json_out(['ok' => false, 'error' => 'Provide id or ref'], 422);

if ($id) {
  $sql = "SELECT * FROM costing_master WHERE costing_id = ? LIMIT 1";
  $stmt = $conn->prepare($sql);
  $stmt->bind_param('s', $id);
} else {
  $sql = "SELECT * FROM costing_master WHERE costing_ref = ? LIMIT 1";
  $stmt = $conn->prepare($sql);
  $stmt->bind_param('s', $ref);
}
$stmt->execute();
$cm = $stmt->get_result()->fetch_assoc();
if (!$cm) json_out(['ok' => false, 'error' => 'Costing not found'], 404);

$linesSql = "
  SELECT
    costing_line_id, line_no, item_code, item_description,
    qty, unit_cost, vat_applicable, vat_rate,
    total_ht, total_vat, total_ttc
  FROM costing_line
  WHERE costing_id = ?
  ORDER BY line_no ASC
";
$stmt2 = $conn->prepare($linesSql);
$stmt2->bind_param('s', $cm['costing_id']);
$stmt2->execute();
$lines = $stmt2->get_result()->fetch_all(MYSQLI_ASSOC);

json_out(['ok' => true, 'item' => $cm, 'lines' => $lines]);
