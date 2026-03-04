<?php
declare(strict_types=1);

require_once __DIR__ . '/../../includes/init.php';

mysqli_report(MYSQLI_REPORT_ERROR | MYSQLI_REPORT_STRICT);
ini_set('log_errors', '1');
error_reporting(E_ALL);


if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'POST') {
  json_response(['ok' => false, 'message' => 'Method not allowed.'], 405);
}

$token = $_POST['csrf_token'] ?? null;
if (!csrf_verify(is_string($token) ? $token : null)) {
  json_response(['ok' => false, 'message' => 'Invalid CSRF token. Refresh and try again.'], 419);
}

$identifier = trim((string)($_POST['identifier'] ?? ''));
$password   = (string)($_POST['password'] ?? '');
$remember   = (int)($_POST['remember'] ?? 0);

if ($identifier === '' || $password === '') {
  json_response(['ok' => false, 'message' => 'Username/email and password are required.'], 422);
}

try {
  $conn = db();

  $sql = "
    SELECT
      ua.user_id,
      ua.employee_id,
      ua.username,
      ua.password_hash,
      ua.role,
      ua.authority_capabilities,
      ua.is_active,
      em.full_name,
      em.email,
      em.department,
      em.status AS employee_status
    FROM user_auth ua
    JOIN employee_master em ON em.employee_id = ua.employee_id
    WHERE ua.username = ? OR em.email = ?
    LIMIT 1
  ";

  $stmt = $conn->prepare($sql);
  $stmt->bind_param('ss', $identifier, $identifier);
  $stmt->execute();
  $user = $stmt->get_result()->fetch_assoc();
  $stmt->close();

  if (!$user || !password_verify($password, (string)$user['password_hash'])) {
    json_response(['ok' => false, 'message' => 'Invalid credentials.'], 401);
  }

  if ((int)$user['is_active'] !== 1) {
    json_response(['ok' => false, 'message' => 'Account disabled. Contact system administrator.'], 403);
  }

  if (strtoupper((string)($user['employee_status'] ?? '')) !== 'ACTIVE') {
    json_response(['ok' => false, 'message' => 'Employee status is not ACTIVE.'], 403);
  }

  if (password_needs_rehash((string)$user['password_hash'], PASSWORD_DEFAULT)) {
    $newHash = password_hash($password, PASSWORD_DEFAULT);
    if ($newHash) {
      $u = $conn->prepare("UPDATE user_auth SET password_hash = ? WHERE user_id = ?");
      $uid = (int)$user['user_id'];
      $u->bind_param('si', $newHash, $uid);
      $u->execute();
      $u->close();
    }
  }

  session_regenerate_id(true);

  $_SESSION['auth'] = [
    'user_id' => (int)$user['user_id'],
    'employee_id' => (string)$user['employee_id'],
    'username' => (string)$user['username'],
    'role' => (string)$user['role'],
    'authority_capabilities' => (string)($user['authority_capabilities'] ?? ''),
    'full_name' => (string)$user['full_name'],
    'email' => (string)$user['email'],
  ];

  $role = strtoupper((string)$user['role']);
  $roleLanding = [
    'ADMIN'      => 'view/admin/index',
    'FINANCE'    => 'view/finance/index',
    'SALES'      => 'view/sales/index',
    'OPERATIONS' => 'view/operation/index',
    'MANAGEMENT' => 'view/management/index',
  ];
  $redirect = $roleLanding[$role] ?? 'view/admin/index';

  $upd = $conn->prepare("UPDATE user_auth SET last_login = NOW() WHERE user_id = ?");
  $uid = (int)$user['user_id'];
  $upd->bind_param('i', $uid);
  $upd->execute();
  $upd->close();

  // MVP note: "remember me" via cookie_lifetime here is not reliable because session_start already ran in init.php.
  // Implement persistent remember tokens later.
  // if ($remember === 1) { ... }

  json_response([
    'ok' => true,
    'message' => 'Login successful.',
    'redirect' => $redirect
  ], 200);

}  catch (Throwable $e) {
  error_log("LOGIN_API_ERROR: " . $e->getMessage());
  json_response([
    'ok' => false,
    'message' => 'Server error.',
    'debug' => $e->getMessage()
  ], 500);
}

