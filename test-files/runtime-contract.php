<?php
declare(strict_types = 1);

$vector = new Ds\Vector([1, 2]);
$vector->push(3);

$image = new Imagick();
$image->newImage(2, 3, 'white', 'png');
$dimensions = $image->getImageGeometry();
$image->clear();

$parallelResult = null;
if (extension_loaded('parallel')) {
    $runtime = new parallel\Runtime();
    try {
        $parallelResult = $runtime->run(static function (int $value): int {
            return $value * 2;
        }, [21])->value();
    } finally {
        $runtime->close();
    }
}

header('Content-Type: application/json');
echo json_encode([
    'zts' => (bool) PHP_ZTS,
    'vector' => $vector->toArray(),
    'dimensions' => $dimensions,
    'parallel' => $parallelResult
], JSON_THROW_ON_ERROR);
