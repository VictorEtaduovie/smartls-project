<?php
declare(strict_types=1);

require_once __DIR__ . '/../../includes/init.php';
require_once __DIR__ . '/../../includes/role_guard.php';

// Allow any roles that can create ops files (adjust if needed)
require_role(['ADMIN','SALES','OPERATIONS','MANAGEMENT','FINANCE']);

header('Content-Type: application/json; charset=utf-8');
mysqli_report(MYSQLI_REPORT_ERROR | MYSQLI_REPORT_STRICT);

function out(int $code, array $payload): void {
  http_response_code($code);
  echo json_encode($payload, JSON_UNESCAPED_SLASHES);
  exit;
}

$conn = db();
$conn->set_charset('utf8mb4');

try {
  if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'GET') {
    out(405, ['ok' => false, 'error' => 'Method not allowed']);
  }

  // Optional search/filter (nice to have)
  $q = trim((string)($_GET['q'] ?? ''));

  $where = "converted_opportunity_id IS NOT NULL AND TRIM(converted_opportunity_id) <> ''";
  $types = "";
  $params = [];

  if ($q !== '') {
    $where .= " AND (converted_opportunity_id LIKE CONCAT('%', ?, '%') OR requester_name LIKE CONCAT('%', ?, '%'))";
    $types .= "ss";
    $params[] = $q;
    $params[] = $q;
  }

  // Distinct opportunities, newest first (if you have converted_at use that; else fallback to id)
  $sql = "
    SELECT
      converted_opportunity_id,
      requester_name
    FROM quote_requests
    WHERE $where
    GROUP BY converted_opportunity_id, requester_name
    ORDER BY MAX(id) DESC
    LIMIT 500
  ";

  $stmt = $conn->prepare($sql);
  if ($types !== '') {
    $stmt->bind_param($types, ...$params);
  }
  $stmt->execute();
  $res = $stmt->get_result();

  $rows = [];
  while ($r = $res->fetch_assoc()) {
    $rows[] = [
      'converted_opportunity_id' => (string)$r['converted_opportunity_id'],
      'requester_name' => (string)($r['requester_name'] ?? ''),
    ];
  }
  $stmt->close();

  out(200, [
    'ok' => true,
    'count' => count($rows),
    'rows' => $rows,
  ]);

} catch (Throwable $e) {
  error_log("get-opportunity.php error: " . $e->getMessage());
  out(500, ['ok' => false, 'error' => 'Server error']);
}
