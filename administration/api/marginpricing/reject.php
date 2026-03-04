<?php
declare(strict_types=1);

require_once __DIR__ . '/../../includes/init.php';
require_once __DIR__ . '/../../includes/role_guard.php';
require_once __DIR__ . '/_util.php';

require_role(['ADMIN','MANAGEMENT']);
require_method('POST');
header('Content-Type: application/json; charset=utf-8');

$conn = db();
mysqli_report(MYSQLI_REPORT_ERROR | MYSQLI_REPORT_STRICT);

$body = read_json_body();
$simId = (int)($body['id'] ?? 0);
$reason = trim((string)($body['reason'] ?? ''));
if ($simId <= 0) json_out(['ok'=>false,'error'=>'id required'], 400);
if ($reason === '') $reason = 'Rejected';

$userId = (int)($_SESSION['auth']['user_id'] ?? 0);
$role   = strtoupper((string)($_SESSION['auth']['role'] ?? ''));

$conn->begin_transaction();
try {
  $st = $conn->prepare("SELECT simulation_ref, status FROM marginpricing_simulations WHERE id=? LIMIT 1");
  $st->bind_param('i', $simId);
  $st->execute();
  $sim = $st->get_result()->fetch_assoc();
  if (!$sim) throw new RuntimeException('Simulation not found');

  $cur = strtoupper((string)$sim['status']);
  if ($cur !== 'SUBMITTED') throw new RuntimeException("Can only reject SUBMITTED (now $cur)");

  $to = 'REJECTED';
  $up = $conn->prepare("UPDATE marginpricing_simulations SET status='REJECTED', rejected_by_user_id=?, rejected_at=NOW(), rejection_reason=? WHERE id=? LIMIT 1");
  $up->bind_param('isi', $userId, $reason, $simId);
  $up->execute();

  $evt = $conn->prepare("INSERT INTO marginpricing_simulation_events (marginpricing_simulation_id, simulation_ref, event, actor_user_id, actor_role, from_status, to_status, message) VALUES (?,?,?,?,?,?,?,?)");
  $ev = 'REJECTED';
  $evt->bind_param('ississss', $simId, $sim['simulation_ref'], $ev, $userId, $role, $cur, $to, $reason);
  $evt->execute();

  $conn->commit();
  json_out(['ok'=>true]);
} catch (Throwable $e) {
  $conn->rollback();
  json_out(['ok'=>false,'error'=>$e->getMessage()], 400);
}
