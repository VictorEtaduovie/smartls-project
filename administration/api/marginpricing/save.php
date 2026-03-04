<?php
declare(strict_types=1);

require_once __DIR__ . '/../../includes/init.php';
require_once __DIR__ . '/../../includes/role_guard.php';
require_once __DIR__ . '/_util.php'; // if you have read_json_body(), json_out(), etc. If not, inline minimal ones below.

require_role(['ADMIN','MANAGEMENT','SALES']);
require_method('POST');

header('Content-Type: application/json; charset=utf-8');

$conn = db();
mysqli_report(MYSQLI_REPORT_ERROR | MYSQLI_REPORT_STRICT);

$body = read_json_body();

$userId = (int)($_SESSION['auth']['user_id'] ?? 0);
$role   = strtoupper((string)($_SESSION['auth']['role'] ?? ''));

$simId = (int)($body['id'] ?? 0);
$simulationRef = trim((string)($body['simulation_ref'] ?? ''));

$costingId = trim((string)($body['costing_id'] ?? ''));
$opsRef    = trim((string)($body['operations_file_reference'] ?? ''));

$clientId  = trim((string)($body['client_id'] ?? ''));
$clientName= trim((string)($body['client_name_cached'] ?? ''));

$currency  = strtoupper(trim((string)($body['currency'] ?? 'XAF')));
$fx        = (float)($body['exchange_rate_to_xaf'] ?? 1.0);

$riskFlag  = (int)($body['risk_flag'] ?? 0);
$riskJust  = (string)($body['risk_justification'] ?? null);

$status    = strtoupper(trim((string)($body['status'] ?? 'DRAFT')));
$linesIn   = $body['lines'] ?? [];

if (!is_array($linesIn)) {
  json_out(['ok'=>false,'error'=>'lines must be array'], 400);
}

$allowedStatuses = ['DRAFT','REVISION']; // save endpoint only for editable states
if (!in_array($status, $allowedStatuses, true)) $status = 'DRAFT';

// If new, generate simulation_ref if missing
if ($simId <= 0 && $simulationRef === '') {
  // Basic ref generator: SLAS-MA-YYYYMMDD-XXXX
  $simulationRef = 'SLAS-MA-' . date('Ymd') . '-' . str_pad((string)random_int(0, 9999), 4, '0', STR_PAD_LEFT);
}

$conn->begin_transaction();

try {
  // If linking costing, enforce APPROVED gating.
  $costingRef = null;
  if ($costingId !== '') {
    $sqlC = "SELECT costing_ref, operations_file_reference, client_id, client_name_cached, status FROM costing_master WHERE costing_id=? LIMIT 1";
    $stC = $conn->prepare($sqlC);
    $stC->bind_param('s', $costingId);
    $stC->execute();
    $c = $stC->get_result()->fetch_assoc();
    if (!$c || strtoupper((string)$c['status']) !== 'APPROVED') {
      throw new RuntimeException('Costing must be APPROVED before pricing simulation.');
    }
    $costingRef = (string)$c['costing_ref'];
    if ($opsRef === '') $opsRef = (string)$c['operations_file_reference'];
    if ($clientId === '') $clientId = (string)$c['client_id'];
    if ($clientName === '') $clientName = (string)$c['client_name_cached'];
  }

  // Recalculate totals server-side (authoritative)
  $totalCost = 0.0;
  $totalSellHT = 0.0;
  $totalSellVAT = 0.0;
  $totalSellTTC = 0.0;

  $normalizedLines = [];
  $lineNo = 0;

  foreach ($linesIn as $ln) {
    $lineNo++;

    $qty = (float)($ln['qty'] ?? 1.0);
    if ($qty <= 0) $qty = 1.0;

    $costUnit = (float)($ln['cost_unit'] ?? $ln['cost'] ?? 0.0);
    $sellUnit = (float)($ln['sell_unit'] ?? $ln['sell'] ?? 0.0);

    $costTotal = $qty * $costUnit;
    $sellTotalHT = $qty * $sellUnit;

    $vatApplicable = (int)($ln['vat_applicable'] ?? $ln['applyVat'] ?? 0) ? 1 : 0;
    $vatRate = (float)($ln['vat_rate'] ?? 0.1925);
    if ($vatRate < 0) $vatRate = 0.0;

    $sellVat = $vatApplicable ? ($sellTotalHT * $vatRate) : 0.0;
    $sellTTC = $sellTotalHT + $sellVat;

    $margin = $sellTotalHT - $costTotal;
    $marginPct = ($sellTotalHT > 0) ? ($margin / $sellTotalHT * 100.0) : 0.0;

    $totalCost += $costTotal;
    $totalSellHT += $sellTotalHT;
    $totalSellVAT += $sellVat;
    $totalSellTTC += $sellTTC;

    $normalizedLines[] = [
      'line_no' => $lineNo,
      'item_code' => trim((string)($ln['item_code'] ?? $ln['code'] ?? '')),
      'item_description' => trim((string)($ln['item_description'] ?? $ln['desc'] ?? '')),
      'qty' => $qty,
      'cost_unit' => $costUnit,
      'cost_total_ht' => round($costTotal, 2),
      'sell_unit' => $sellUnit,
      'sell_total_ht' => round($sellTotalHT, 2),
      'vat_applicable' => $vatApplicable,
      'vat_rate' => $vatRate,
      'sell_total_vat' => round($sellVat, 2),
      'sell_total_ttc' => round($sellTTC, 2),
      'margin_amount' => round($margin, 2),
      'margin_percent' => round($marginPct, 4),
      'quote_remarks' => trim((string)($ln['quote_remarks'] ?? $ln['remarks'] ?? '')),
      'print_on_quote' => (int)($ln['print_on_quote'] ?? $ln['printOnQuote'] ?? 1) ? 1 : 0,
      'is_ad_hoc' => (int)($ln['is_ad_hoc'] ?? $ln['isAdHoc'] ?? 0) ? 1 : 0,
      'source_costing_line_id' => $ln['source_costing_line_id'] ?? null,
    ];
  }

  $marginAmount = $totalSellHT - $totalCost;
  $marginPercent = ($totalSellHT > 0) ? ($marginAmount / $totalSellHT * 100.0) : 0.0;

  // risk flag if any negative margin line
  $riskFlag = 0;
  foreach ($normalizedLines as $nl) {
    if ($nl['margin_amount'] < 0) { $riskFlag = 1; break; }
  }
  if ($riskFlag && (!$riskJust || strlen(trim($riskJust)) < 5)) {
    // keep as risk but allow save; submission endpoint will enforce justification
  }

  if ($simId <= 0) {
    $sqlI = "
      INSERT INTO marginpricing_simulations (
        simulation_ref, operations_file_reference,
        costing_id, costing_ref,
        client_id, client_name_cached,
        currency, exchange_rate_to_xaf,
        total_cost_ht, total_sell_ht, total_sell_vat, total_sell_ttc,
        margin_amount, margin_percent,
        risk_flag, risk_justification,
        status, issued_by_user_id
      ) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
    ";
    $stI = $conn->prepare($sqlI);
    $stI->bind_param(
      'ssssssssddddddissi',
      $simulationRef, ($opsRef !== '' ? $opsRef : null),
      ($costingId !== '' ? $costingId : null), ($costingRef ?? null),
      ($clientId !== '' ? $clientId : null), ($clientName !== '' ? $clientName : null),
      $currency, $fx,
      $totalCost, $totalSellHT, $totalSellVAT, $totalSellTTC,
      $marginAmount, $marginPercent,
      $riskFlag, $riskJust,
      $status, $userId
    );
    $stI->execute();
    $simId = (int)$conn->insert_id;

    // event
    $evt = $conn->prepare("INSERT INTO marginpricing_simulation_events (marginpricing_simulation_id, simulation_ref, event, actor_user_id, actor_role, to_status, message) VALUES (?,?,?,?,?,?,?)");
    $ev = 'CREATED';
    $msg = 'Simulation created';
    $evt->bind_param('ississs', $simId, $simulationRef, $ev, $userId, $role, $status, $msg);
    $evt->execute();
  } else {
    // Lock check: cannot edit approved/quoted unless status is REVISION (handled by unlock endpoint)
    $stL = $conn->prepare("SELECT status FROM marginpricing_simulations WHERE id=? LIMIT 1");
    $stL->bind_param('i', $simId);
    $stL->execute();
    $row = $stL->get_result()->fetch_assoc();
    if (!$row) throw new RuntimeException('Simulation not found');
    $curStatus = strtoupper((string)$row['status']);
    if (in_array($curStatus, ['APPROVED','QUOTED'], true)) {
      throw new RuntimeException('Simulation is locked. Unlock to REVISION before editing.');
    }

    $sqlU = "
      UPDATE marginpricing_simulations SET
        operations_file_reference=?,
        costing_id=?, costing_ref=?,
        client_id=?, client_name_cached=?,
        currency=?, exchange_rate_to_xaf=?,
        total_cost_ht=?, total_sell_ht=?, total_sell_vat=?, total_sell_ttc=?,
        margin_amount=?, margin_percent=?,
        risk_flag=?, risk_justification=?,
        status=?
      WHERE id=?
      LIMIT 1
    ";
    $stU = $conn->prepare($sqlU);
    $stU->bind_param(
      'ssssssddddddisssi',
      ($opsRef !== '' ? $opsRef : null),
      ($costingId !== '' ? $costingId : null), ($costingRef ?? null),
      ($clientId !== '' ? $clientId : null), ($clientName !== '' ? $clientName : null),
      $currency, $fx,
      $totalCost, $totalSellHT, $totalSellVAT, $totalSellTTC,
      $marginAmount, $marginPercent,
      $riskFlag, $riskJust,
      $status,
      $simId
    );
    $stU->execute();

    $evt = $conn->prepare("INSERT INTO marginpricing_simulation_events (marginpricing_simulation_id, simulation_ref, event, actor_user_id, actor_role, from_status, to_status, message) VALUES (?,?,?,?,?,?,?,?)");
    $ev = 'UPDATED';
    $msg = 'Simulation updated';
    $evt->bind_param('ississss', $simId, $simulationRef, $ev, $userId, $role, $curStatus, $status, $msg);
    $evt->execute();

    // replace lines (simple and safe)
    $del = $conn->prepare("DELETE FROM marginpricing_simulation_lines WHERE marginpricing_simulation_id=?");
    $del->bind_param('i', $simId);
    $del->execute();
  }

  // insert lines
  $insL = $conn->prepare("
    INSERT INTO marginpricing_simulation_lines (
      marginpricing_simulation_id, simulation_ref,
      line_no, item_code, item_description, qty,
      cost_unit, cost_total_ht,
      sell_unit, sell_total_ht,
      vat_applicable, vat_rate, sell_total_vat, sell_total_ttc,
      margin_amount, margin_percent,
      quote_remarks, print_on_quote,
      is_ad_hoc, source_costing_line_id
    ) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
  ");

  foreach ($normalizedLines as $nl) {
    $insL->bind_param(
      'isisssddddiddddddsiis',
      $simId, $simulationRef,
      $nl['line_no'],
      $nl['item_code'],
      $nl['item_description'],
      $nl['qty'],
      $nl['cost_unit'],
      $nl['cost_total_ht'],
      $nl['sell_unit'],
      $nl['sell_total_ht'],
      $nl['vat_applicable'],
      $nl['vat_rate'],
      $nl['sell_total_vat'],
      $nl['sell_total_ttc'],
      $nl['margin_amount'],
      $nl['margin_percent'],
      $nl['quote_remarks'],
      $nl['print_on_quote'],
      $nl['is_ad_hoc'],
      $nl['source_costing_line_id']
    );
    $insL->execute();
  }

  $conn->commit();

  json_out([
    'ok' => true,
    'id' => $simId,
    'simulation_ref' => $simulationRef
  ]);
} catch (Throwable $e) {
  $conn->rollback();
  json_out(['ok'=>false,'error'=>$e->getMessage()], 400);
}
