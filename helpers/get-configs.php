<?php

namespace SUPT\StarterpackForms\Helpers;

// The default secret of versions before 2.0.0: public, so never accepted
const FORMS_SECRET_OLD_DEFAULT = 'spck';

/**
 * Used to protect sending forms from unauthorized clients.
 *
 * Set it with the WORDPRESS_FORMS_SECRET environment variable or the `forms_secret` option,
 * to the same value as the front end's WORDPRESS_FORMS_SECRET.
 *
 * @return string|false The configured secret, or false when none is set: every request is then refused
 */
function get_forms_secret() {
	if (!empty($_ENV['WORDPRESS_FORMS_SECRET'])) {
		$secret = $_ENV['WORDPRESS_FORMS_SECRET'];
	}
	else {
		$secret = get_option('forms_secret');
	}

	if (!is_string($secret) || '' === $secret || FORMS_SECRET_OLD_DEFAULT === $secret) {
		return false;
	}

	return $secret;
}

/**
 * @param mixed $given The secret sent with the request
 */
function is_forms_secret_valid($given) {
	$secret = get_forms_secret();

	return false !== $secret
		&& is_string($given)
		&& hash_equals($secret, $given);
}


function get_hcaptcha_secret() {
	if (!empty($_ENV['WORDPRESS_HCAPTCHA_SECRET'])) {
		return $_ENV['WORDPRESS_HCAPTCHA_SECRET'];
	}

	$opt_hcaptcha_form_secret = get_option('forms_hcaptcha_secret');
	if (!empty($opt_hcaptcha_form_secret)) return $opt_hcaptcha_form_secret;

	return false;
}
