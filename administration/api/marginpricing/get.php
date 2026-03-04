<?php
declare(strict_types=1);

require_once __DIR__ . '/../../includes/init.php';
require_once __DIR__ . '/../../includes/role_guard.php';

require_role(['ADMIN','MANAGEMENT','SALES','FINANCE','OPERATIONS']);
header('Content-Type: application/json; charset=utf-8');

$conn = db();
mysqli_report(MYSQLI_REPORT_ERROR | MYSQLI_REPORT_STRICT);

$simRef = (string)($_GET['simulation_ref'] ?? '');
$simId  = (string)($_GET['id'] ?? '');

if ($simRef === '' && $simId === '') {
  http_response_code(400);
  echo json_encode(['ok'=>false,'error'=>'simulation_ref or id required']);
  exit;
}

$sql = "
  SELECT *
  FROM marginpricing_simulations
  WHERE " . ($simId !== '' ? "id = ?" : "simulation_ref = ?") . "
  LIMIT 1
";
$stmt = $conn->prepare($sql);
$stmt->bind_param('s', $simId !== '' ? $simId : $simRef);
$stmt->execute();

$sim = $stmt->get_result()->fetch_assoc();
if (!$sim) {
  http_response_code(404);
  echo json_encode(['ok'=>false,'error'=>'Simulation not found']);
  exit;
}

$sqlL = "
  SELECT *
  FROM marginpricing_simulation_lines
  WHERE marginpricing_simulation_id = ?
  ORDER BY line_no ASC
";
$stmt2 = $conn->prepare($sqlL);
$simIdInt = (int)$sim['id'];
$stmt2->bind_param('i', $simIdInt);
$stmt2->execute();

$lines = [];
$res2 = $stmt2->get_result();
while ($row = $res2->fetch_assoc()) $lines[] = $row;

echo json_encode(['ok'=>true,'simulation'=>$sim,'lines'=>$lines], JSON_UNESCAPED_UNICODE);
