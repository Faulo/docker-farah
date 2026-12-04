<?php
declare(strict_types = 1);

header('Content-Type: application/json');
echo json_encode([
    'cwd' => str_replace('\\', '/', getcwd()),
    'fixture' => file_get_contents('data/private/fixture.txt'),
    'bootstrap' => 'app-root-bootstrap'
], JSON_THROW_ON_ERROR);
exit;
