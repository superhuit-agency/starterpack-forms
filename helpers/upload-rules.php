<?php

namespace SUPT\StarterpackForms\Helpers;

/**
 * What an anonymous visitor may upload through a form's file field.
 *
 * Uploads are served publicly from the uploads folder, so nothing here may be something
 * a server would execute or a browser would render as a page.
 *
 * Tests: tests/form-upload.test.sh
 */

// A field's `accept` can only narrow this list
const UPLOAD_ALLOWED_EXTENSIONS = [
	'pdf', 'jpg', 'jpeg', 'png', 'gif', 'txt', 'csv', 'rtf', 'doc', 'docx', 'xls', 'xlsx', 'ppt',
];

// Refused anywhere in a filename, since Apache can run `x.php.jpg` as PHP
const UPLOAD_EXECUTABLE_EXTENSIONS = '/^(php\d*|pht|phtml|phar|phps|shtml|cgi|pl|py|sh|asp|aspx|jsp)$/';

// For a field with no `maxFilesize`
const UPLOAD_DEFAULT_MAX_MEGABYTES = 20;

// Same unit as the `M` of Symfony's File constraint, which checks the finished file on submit
const UPLOAD_BYTES_PER_MEGABYTE = 1000 * 1000;

function is_upload_id($id) {
	return is_string($id)
		&& 1 === preg_match('/\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i', $id);
}

/**
 * A single filename that stays in its folder, compared as is rather than sanitised:
 * the upload and submit handlers must resolve the same name to the same path.
 *
 * `<`, `>` and `"` are refused because the name is printed in the notification email.
 */
function is_upload_filename($name) {
	return is_string($name)
		&& '' !== $name
		&& strlen($name) <= 255
		&& '.' !== $name[0]
		&& 1 === preg_match('//u', $name)
		&& 0 === preg_match('/[\/\\\\<>"\x00-\x1f\x7f]/', $name);
}

/**
 * @param string $filename
 * @param string $accept The field's `accept`: comma-separated extensions or MIME types
 */
function is_upload_extension_allowed($filename, $accept = '') {
	$parts = explode('.', strtolower($filename));
	$extension = array_pop($parts);
	array_shift($parts); // The start of the name can be anything, as in `php.pdf`

	if ( !in_array($extension, UPLOAD_ALLOWED_EXTENSIONS, true) ) return false;

	foreach ($parts as $part) {
		if ( preg_match(UPLOAD_EXECUTABLE_EXTENSIONS, $part) ) return false;
	}

	$tokens = array_filter(array_map('trim', explode(',', strtolower((string) $accept))));
	if ( empty($tokens) ) return true;

	$mimes = (array) supt_get_extension_mimetype($extension);
	foreach ($tokens as $token) {
		if ( false !== strpos($token, '/') ) {
			foreach ($mimes as $mime) {
				if ( $token === $mime || ('/*' === substr($token, -2) && 0 === strpos($mime, substr($token, 0, -1))) ) return true;
			}
			continue;
		}

		// By MIME type too, because the client lets `.jpeg` through an accept of `.jpg`
		$token = ltrim($token, '.');
		if ( $token === $extension || array_intersect($mimes, (array) supt_get_extension_mimetype($token)) ) return true;
	}

	return false;
}

/**
 * The extensions a field really accepts, for error messages: the allowlist, narrowed by its `accept`.
 *
 * @return string Like `.pdf, .txt`
 */
function upload_allowed_extensions_label($accept = '') {
	$allowed = array_filter(UPLOAD_ALLOWED_EXTENSIONS, function ($extension) use ($accept) {
		return is_upload_extension_allowed("file.$extension", $accept);
	});

	return implode(', ', array_map(function ($extension) { return ".$extension"; }, $allowed));
}

function upload_max_megabytes($attrs) {
	return ( !empty($attrs['maxFilesize']) && $attrs['maxFilesize'] > 0 )
		? $attrs['maxFilesize']
		: UPLOAD_DEFAULT_MAX_MEGABYTES;
}
