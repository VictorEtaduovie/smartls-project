<?php


declare(strict_types=1);

header('Content-Type: application/json; charset=utf-8');

require_once __DIR__ . '/../config/db.php'; // adjust to your real db bootstrap

function json_exit(bool $ok, string $error = '', int $code = 200): void {
  http_response_code($code);
  echo json_encode(['ok' => $ok, 'error' => $error], JSON_UNESCAPED_UNICODE);
  exit;
}

// Make mysqli throw exceptions (so we can catch and return JSON)
mysqli_report(MYSQLI_REPORT_ERROR | MYSQLI_REPORT_STRICT);

try {
  if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    json_exit(false, 'Invalid request method', 405);
  }

  $fullName = trim($_POST['full_name'] ?? '');
  $email    = trim($_POST['email'] ?? '');
  $phone    = trim($_POST['phone'] ?? '');
  $message  = trim($_POST['message'] ?? '');

  if ($fullName === '' || $message === '' || !filter_var($email, FILTER_VALIDATE_EMAIL)) {
    json_exit(false, 'Please fill in all required fields correctly.', 400);
  }

  // Optional fields / defaults per schema
  $companyName = null; // not collected by your form
  $enquiryType = 'GENERAL_ENQUIRY'; // default matches schema
  $status      = 'NEW';             // default matches schema

  // Treat empty phone as NULL
  if ($phone === '') $phone = null;

  $conn = db();

  $sql = "
    INSERT INTO contact_enquires (
      enquiry_id,
      full_name,
      company_name,
      email,
      phone,
      enquiry_type,
      message,
      status
    ) VALUES (
      UUID(),
      ?, ?, ?, ?, ?, ?, ?
    )
  ";

  $stmt = $conn->prepare($sql);

  // bind_param does not like literals; use variables only
  $stmt->bind_param(
    'sssssss',
    $fullName,
    $companyName,
    $email,
    $phone,
    $enquiryType,
    $message,
    $status
  );

  $stmt->execute();

  json_exit(true);

} catch (Throwable $e) {
  // Log the real error server-side; do not leak internals to the user
  error_log('Contact submit error: ' . $e->getMessage());
  json_exit(false, 'Server error. Please try again later.', 500);
}













