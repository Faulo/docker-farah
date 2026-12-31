<?php
use Slothsoft\Farah\FarahUrl\FarahUrlStreamIdentifier;
use Slothsoft\Farah\Http\MessageFactory;
use Slothsoft\Farah\Kernel;
use Slothsoft\Farah\RequestStrategy\LookupAssetStrategy;
use Slothsoft\Farah\RequestStrategy\LookupPageStrategy;
use Slothsoft\Farah\ResponseStrategy\SendHeaderAndBodyStrategy;

$appRoot = getenv('FARAH_APP_ROOT');
if ($appRoot !== false && $appRoot !== '' && !@chdir($appRoot)) {
    http_response_code(500);
    throw new RuntimeException('Unable to enter FARAH_APP_ROOT directory: ' . $appRoot);
}

require_once getenv('FARAH_AUTOLOAD_FILE');

$request = MessageFactory::createServerRequest($_SERVER, $_REQUEST, $_FILES);
if (getenv('FARAH_TRUST_X_FORWARDED_PROTO') !== '0') {
    $scheme = strtolower($request->getHeaderLine('X-Forwarded-Proto'));
    if ($scheme === 'http' || $scheme === 'https') {
        $uri = $request->getUri()->withScheme($scheme);
        // Guzzle falls back to SERVER_PORT when Host omits the public port.
        if (!preg_match('~:[0-9]+$~D', $_SERVER['HTTP_HOST'] ?? '')) {
            $uri = $uri->withPort(null);
        }
        $request = $request->withUri($uri, true);
    }
}

if (preg_match('~^/[^/]+@[^/]+~', $request->getUri()->getPath())) {
    $requestStrategy = new LookupAssetStrategy();
} else {
    $pageType = getenv('FARAH_PAGE_TYPE');
    $defaultStream = $pageType
        ? FarahUrlStreamIdentifier::createFromString($pageType)
        : null;
    $requestStrategy = new LookupPageStrategy(null, $defaultStream);
}
$responseStrategy = new SendHeaderAndBodyStrategy();

$kernel = Kernel::getInstance();
$kernel->handle($requestStrategy, $responseStrategy, $request);
