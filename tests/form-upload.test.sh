#!/usr/bin/env bash
#
# Tests for the upload and submit handlers (submission.php): the real handlers and Symfony's real validator,
# with WordPress stubbed, against folders in a temp directory. Ported from superhuit-agency/Romande-Energie-CAD#455.
# Needs PHP and `composer install`. Nothing reaches WordPress or a server.
#
#   tests/form-upload.test.sh

set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLUGIN="$ROOT"

if [ ! -f "$PLUGIN/vendor/autoload.php" ]; then
	echo "Run composer install in $PLUGIN first" >&2
	exit 1
fi

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

FAILURES=0
pass() { printf '  ok   %s\n' "$1"; }
fail() {
	printf '  FAIL %s\n' "$1"
	FAILURES=$((FAILURES + 1))
}
check() { # check <description> <command…>
	local description=$1
	shift
	if "$@"; then pass "$description"; else fail "$description"; fi
}
contains() { grep -qF -- "$2" "$1"; }
lacks() { ! grep -qF -- "$2" "$1"; }
exists() { [ -e "$1" ]; }
absent() { [ ! -e "$1" ]; }
status_is() { contains "$OUT" "STATUS $1"; }
no_fatal() { lacks "$OUT" 'Uncaught' && lacks "$OUT" 'Fatal error'; }
refused() { lacks "$OUT" 'STATUS 200' && contains "$OUT" 'STATUS' && no_fatal; }
accepted() { status_is 200 && no_fatal; }

# WordPress and ACF stubbed. Form 7 is published, 8 is a draft and 9 is a page.
cat > "$WORK/harness.php" << 'EOF'
<?php
namespace SUPT\StarterpackForms\Type {
	const NAME = 'form';
	const META_KEY_FIELDS_NAME = 'form_fields';
}
namespace SUPT\StarterpackForms\ResultList {
	const META_KEY_FORM_SUBMISSION = 'form_submission';
	const SETTING_SAVE_TO_DB = 'save_to_db';
	const SETTING_SAVE_TO_DB_N_SEND_NOTIF = 'save_to_db_and_notify';
}
namespace {
	error_reporting(E_ALL);
	ini_set('display_errors', '1');
	ini_set('log_errors', '0');

	function add_action() {}
	function do_action() {}
	function add_post_meta() { return true; }
	function apply_filters($hook, $value) { return $value; }
	function trailingslashit($path) { return rtrim($path, '/\\') . '/'; }
	function wp_upload_dir() { return ['basedir' => getenv('UPLOADS'), 'baseurl' => 'http://example.test/uploads']; }
	function get_post_type($id) { return [7 => 'form', 8 => 'form', 9 => 'page'][$id] ?? false; }
	function get_post_status($id) { return [7 => 'publish', 8 => 'draft', 9 => 'publish'][$id] ?? false; }
	function get_option($name) {
		if ('forms_secret' !== $name) return false;
		$secret = getenv('OPTION_SECRET');
		return false === $secret ? 'forms-s3cret' : $secret; // OPTION_SECRET= (empty) means not configured
	}
	function get_field($name, $id = null) {
		if ('form_fields' !== $name) return null;
		return [
			['block' => 'supt/input-text', 'attributes' => ['name' => 'nom', 'required' => true]],
			['block' => 'supt/input-file', 'attributes' => ['name' => 'cv', 'accept' => '.pdf, .txt', 'maxFilesize' => 1]],
			['block' => 'supt/input-file', 'attributes' => ['name' => 'open']],
			['block' => 'supt/input-file', 'attributes' => ['name' => 'by_mime', 'accept' => 'application/pdf', 'nbFiles' => 2]],
			['block' => 'supt/input-file', 'attributes' => ['name' => 'slides', 'accept' => '.pptx, .pdf']],
		];
	}
	function get_theme_mod() { return null; }
	function get_bloginfo() { return 'Site'; }
	function get_site_url() { return 'http://example.test'; }
	function admin_url() { return 'http://example.test/wp-admin/'; }
	function get_the_title() { return 'Form'; }
	function size_format($bytes) { return "$bytes B"; }
	function __($text) { return $text; }
	function _x($text) { return $text; }
	function wp_unslash($value) { return is_array($value) ? array_map('wp_unslash', $value) : (is_string($value) ? stripslashes($value) : $value); }
	function add_magic_quotes($value) { return is_array($value) ? array_map('add_magic_quotes', $value) : (is_string($value) ? addslashes($value) : $value); }
	function wp_mail($to, $subject, $body) { echo "MAIL $body\n"; return true; }
	function status_header($status) { echo "STATUS $status\n"; }
	function wp_send_json_error($data) { echo 'ERROR ' . json_encode($data, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES) . "\n"; }
	function wp_send_json_success($data) { echo 'SUCCESS ' . json_encode($data, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES) . "\n"; }
}
namespace SUPT\StarterpackForms\Helpers {
	function is_form_post_type($id) { return \get_post_type($id) === 'form'; }
	function get_template_part($file, $context) { return json_encode($context['data'] ?? [], JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES); }
}
namespace {
	require getenv('PLUGIN') . '/vendor/autoload.php';
	foreach (['get-configs', 'mime-types', 'rrmdir', 'upload-rules'] as $helper) {
		if (file_exists(getenv('PLUGIN') . "/helpers/$helper.php")) require getenv('PLUGIN') . "/helpers/$helper.php";
	}
	require getenv('PLUGIN') . '/submission.php';

	$action = 'upload' === $argv[1] ? 'upload-file' : 'submit-form';
	$_GET = ['spckforms-action' => $action, 'spckforms-secret' => false === getenv('SECRET') ? 'forms-s3cret' : getenv('SECRET')];
	$_POST = [];
	$_SERVER['REMOTE_ADDR'] = '203.0.113.7';

	foreach (array_slice($argv, 2) as $arg) {
		[$key, $value] = explode('=', $arg, 2);
		if ('text' === $key) $_POST['data'] = 'data:text/plain;base64,' . base64_encode($value);
		elseif ('bytes' === $key) $_POST['data'] = 'data:text/plain;base64,' . base64_encode(str_repeat('a', (int) $value));
		elseif ('[]' === substr($key, -2)) $_POST[substr($key, 0, -2)][] = $value;
		else $_POST[$key] = $value;
	}
	$_POST = add_magic_quotes($_POST); // As wp-settings.php does before `init`

	$submission = new SUPT\StarterpackForms\Submission\Submission();
	'upload' === $argv[1] ? $submission->handle_file_upload() : $submission->handle_submit();
}
EOF

# Deep enough that any traversal in these tests stays in $WORK
UPLOADS="$WORK/site/wp-content/uploads"
FILES="$UPLOADS/form-files"
U=3f2b8c1e-9a4d-4e7b-8c21-5d6f7a8b9c0d
OUT="$WORK/out"

fresh() {
	rm -rf "$WORK/site"
	mkdir -p "$FILES" "$UPLOADS/canary"
	echo keep > "$UPLOADS/canary/keep.txt"
}
run() { # run <upload|submit> <key=value…>: one request, its response in $OUT
	env PLUGIN="$PLUGIN" UPLOADS="$UPLOADS" php "$WORK/harness.php" "$@" > "$OUT" 2>&1
}
upload() { # upload <key> <name> [<key=value>…]: an otherwise valid upload to form 7
	local key=$1 name=$2
	shift 2
	if [ $# -eq 0 ]; then set -- text=hello; fi
	run upload formId=7 "id=$U" "key=$key" "name=$name" "$@"
}

echo "A real upload"
fresh
umask 0 # So the check on permissions below tests the mode the handler asks for, whatever the server's umask
upload cv notes.txt
umask 022
check "is accepted" accepted
check "is written where the submit handler looks" exists "$FILES/$U/cv/notes.txt"
check "in a folder that isn't world-writable" php -r "exit(fileperms('$FILES/$U/cv') & 0002 ? 1 : 0);"

fresh
upload cv notes.txt text=part1-
upload cv notes.txt text=part2
check "appends its chunks" contains "$FILES/$U/cv/notes.txt" 'part1-part2'

fresh
upload cv 'Facture été 2026 (copie).txt'
check "keeps spaces and accents in its name" exists "$FILES/$U/cv/Facture été 2026 (copie).txt"

fresh
upload cv NOTES.TXT
check "matches its extension whatever the case" accepted

echo "Traversal"
fresh
run upload formId=7 'id=../escape-id' key=cv name=notes.txt text=x
check "in id is refused" refused
check "in id writes nothing" absent "$UPLOADS/escape-id"

fresh
run upload formId=7 "id=$U" 'key=../../../escape-key' name=notes.txt text=x
check "in key is refused" refused
check "in key writes nothing" absent "$UPLOADS/escape-key"

fresh
upload cv '../../../escape-name.txt'
check "in name is refused" refused
check "in name writes nothing" absent "$UPLOADS/escape-name.txt"

fresh
upload cv '..\..\..\escape-name.txt'
check "with backslashes in name is refused" refused

fresh
run upload formId=7 "id=$U" key=cv 'name[]=x.txt' text=x
check "through an array in name is refused without a fatal error" refused

fresh
run upload formId=7 "id[]=$U" key=cv name=x.txt text=x
check "through an array in id is refused without a fatal error" refused

fresh
upload cv '"><img src=x>.txt'
check "HTML in name is refused, since the notification email prints it" refused

fresh
upload cv "Facture d'été.txt"
check "an apostrophe in name is accepted" accepted
check "and is written without WordPress's slash" exists "$FILES/$U/cv/Facture d'été.txt"

echo "Extensions"
for name in shell.php shell.PHP shell.phtml shell.phar shell.php5 .htaccess x.php.jpg x.phtml.pdf x.php. noextension; do
	fresh
	upload open "$name"
	check "$name is refused on a field with no accept" refused
	check "$name isn't written" absent "$FILES/$U/open/$name"
done

for name in page.html page.svg script.js; do
	fresh
	upload open "$name"
	check "$name is refused on a field with no accept" refused
done

fresh
upload open report.pdf
check "report.pdf is accepted on a field with no accept" accepted

fresh
upload cv photo.png
check "an allowed extension outside the field's accept is refused" refused
check "and the message lists the field's extensions" contains "$OUT" 'Allowed files are .pdf, .txt.'

fresh
upload slides deck.pptx
check "an accept naming an extension off the allowlist doesn't allow it" refused
check "and the message lists only what the allowlist allows" contains "$OUT" 'Allowed files are .pdf.'

fresh
upload open shell.php
check "on a field with no accept, the message lists the allowlist" contains "$OUT" 'Allowed files are .pdf, .jpg,'

fresh
upload by_mime report.pdf
check "accept as a MIME type allows its extension" accepted

fresh
upload by_mime notes.txt
check "accept as a MIME type refuses other extensions" refused

echo "Form membership"
fresh
run upload "id=$U" key=cv name=notes.txt text=x
check "no form is refused" refused
check "no form creates no folder" absent "$FILES/$U"

for form in 404 8 9 abc; do
	fresh
	run upload "formId=$form" "id=$U" key=cv name=notes.txt text=x
	check "form $form is refused" refused
	check "form $form creates no folder" absent "$FILES/$U"
done
check "and the refusal carries the error message" contains "$OUT" '"__global":"'

fresh
upload nom notes.txt
check "a key that isn't a file field is refused" refused

fresh
upload unknown notes.txt
check "an unknown key is refused" refused

echo "Limits"
fresh
upload cv notes.txt bytes=600000
check "a first chunk under the limit is accepted" accepted
upload cv notes.txt bytes=600000
check "a chunk taking the file over the limit is refused" refused
check "and removes what was uploaded" absent "$FILES/$U/cv/notes.txt"

fresh
mkdir -p "$FILES/$U/open"
truncate -s 20000000 "$FILES/$U/open/big.pdf" 2> /dev/null || php -r "\$f=fopen('$FILES/$U/open/big.pdf','w');ftruncate(\$f,20000000);"
upload open big.pdf
check "a field with no maxFilesize still has a cap" refused

fresh
upload cv one.txt
upload cv two.txt
check "a file beyond nbFiles is refused" refused
check "and isn't written" absent "$FILES/$U/cv/two.txt"

fresh
upload by_mime one.pdf
upload by_mime two.pdf
check "a second file is accepted when nbFiles allows it" accepted
upload by_mime three.pdf
check "a third isn't" refused

fresh
upload cv notes.txt 'data=not a data url'
check "undecodable data is refused" refused
check "and writes nothing" absent "$FILES/$U/cv/notes.txt"

echo "The secret"
secret_run() { # secret_run <option secret> <sent secret> <upload|submit> <key=value…>
	local option=$1 sent=$2
	shift 2
	env PLUGIN="$PLUGIN" UPLOADS="$UPLOADS" OPTION_SECRET="$option" SECRET="$sent" php "$WORK/harness.php" "$@" > "$OUT" 2>&1
}

fresh
secret_run forms-s3cret wrong upload formId=7 "id=$U" key=cv name=notes.txt text=x
check "a wrong secret is still refused" status_is 401

fresh
secret_run forms-s3cret '' upload formId=7 "id=$U" key=cv name=notes.txt text=x
check "an empty secret is refused" status_is 401

fresh
secret_run '' spck upload formId=7 "id=$U" key=cv name=notes.txt text=x
check "the old default secret is refused on upload when none is configured" status_is 401
check "and writes nothing" absent "$FILES/$U"

fresh
secret_run '' spck submit id=7 nom=Ana
check "the old default secret is refused on submit when none is configured" status_is 401
check "and sends nothing" lacks "$OUT" 'MAIL'

fresh
secret_run '' '' submit id=7 nom=Ana
check "an empty secret is refused when none is configured" status_is 401

fresh
secret_run spck spck submit id=7 nom=Ana
check "a configured secret equal to the old default is refused" status_is 401

echo "Submitting"
fresh
run submit id=7 'uploadId=../canary'
check "a traversal uploadId failing validation is refused" refused
check "leaves the folder it points at" exists "$UPLOADS/canary/keep.txt"

fresh
run submit id=7 nom=Ana 'uploadId=../canary' 'cv[]=keep.txt'
check "a traversal uploadId passing validation is refused" refused
check "and sends nothing" lacks "$OUT" 'MAIL'

fresh
run submit id=7 'uploadId[]=../canary'
check "an array uploadId is refused without a fatal error" refused
check "and leaves the folder it points at" exists "$UPLOADS/canary/keep.txt"

fresh
upload cv notes.txt
run submit id=7 "uploadId=$U" 'cv[]=notes.txt'
check "a failing validation with a real upload is refused" refused
check "and still removes that upload" absent "$FILES/$U"
check "and only that" exists "$FILES"

fresh
mkdir -p "$FILES/$U/cv"
run submit id=7 nom=Ana "uploadId=$U" 'cv[]=../../../canary/keep.txt'
check "a traversal filename is refused" refused
check "and isn't read" lacks "$OUT" 'canary/keep.txt'
check "and sends nothing" lacks "$OUT" 'MAIL'

fresh
run submit id=7 nom=Ana 'cv[]=../canary/keep.txt'
check "a filename without an uploadId is refused" refused
check "and isn't read" lacks "$OUT" 'canary/keep.txt'

fresh
mkdir -p "$FILES/$U/cv"
run submit id=7 nom=Ana "uploadId=$U" 'cv[]=ghost.txt'
check "a missing file is refused" refused
check "as a field error" contains "$OUT" '"cv"'

fresh
run submit id=7 nom=Ana "uploadId=$U" 'cv=notes.txt'
check "files sent as a string are refused without a fatal error" no_fatal

fresh
run submit id=7 nom=Ana
check "a form with no file sends" accepted
check "and creates no upload folder" absent "$FILES/$U"

echo "Upload, then submit"
fresh
upload cv 'Facture été.txt' text=part1-
upload cv 'Facture été.txt' text=part2
run submit id=7 nom=Ana "uploadId=$U" 'cv[]=Facture été.txt'
check "sends" accepted
check "and links the file in the notification, percent-encoded" contains "$OUT" "http://example.test/uploads/form-files/$U/cv/Facture%20%C3%A9t%C3%A9.txt"
check "and keeps the file" exists "$FILES/$U/cv/Facture été.txt"

fresh
upload cv "Lettre d'intention.txt"
run submit id=7 nom=Ana "uploadId=$U" "cv[]=Lettre d'intention.txt"
check "with an apostrophe in its name sends" accepted
check "and links the file without WordPress's slash" contains "$OUT" "http://example.test/uploads/form-files/$U/cv/Lettre%20d%27intention.txt"

fresh
upload cv 'a#b?c%d.txt'
run submit id=7 nom=Ana "uploadId=$U" 'cv[]=a#b?c%d.txt'
check "with # ? and % in its name sends" accepted
check "and links the whole name" contains "$OUT" "http://example.test/uploads/form-files/$U/cv/a%23b%3Fc%25d.txt"

fresh
upload by_mime report.txt
run submit id=7 nom=Ana "uploadId=$U" 'by_mime[]=report.txt'
check "a file refused at upload fails at submit, without a fatal error" refused

if [ "$FAILURES" -gt 0 ]; then
	printf '\n%s failed\n' "$FAILURES"
	exit 1
fi
printf '\nAll passed\n'
