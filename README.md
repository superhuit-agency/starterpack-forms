
# Starterpack Forms

WordPress plugin with form Custom Post Type for Superhuit's Starterpack stack.

## Requirements

- Requires PHP 7.4+
- Requires WordPress 5.8+


## Configuration

Set the forms secret, the same value as the front end's `WORDPRESS_FORMS_SECRET`, with either:

- the `WORDPRESS_FORMS_SECRET` environment variable, or
- the `forms_secret` option: `wp option update forms_secret "$(openssl rand -hex 32)"`

Since 2.0.0 there is no default secret. Without one, every submission and upload is refused and the admin shows an error notice. The old default `spck` is refused even when set explicitly.

## File uploads

`?spckforms-action=upload-file` takes `formId`, `key`, `id`, `name` and `data` (a base64 data URL chunk). An upload is refused unless:

- `formId` is a published form and `key` is the name of one of its `supt/input-file` fields (404)
- `id` is a UUID and `name` is a single filename (400)
- the extension is in the allowlist (`pdf, jpg, jpeg, png, gif, txt, csv, rtf, doc, docx, xls, xlsx, ppt`), and in the field's `accept` when set (415)
- the file count stays within `nbFiles` (400) and the size within `maxFilesize`, or 20 MB when unset (413)

On submit, `uploadId` must be empty or a UUID, so a failed validation only deletes `form-files/<uuid>`.

## Tests

```sh
composer install
tests/form-upload.test.sh
```

The script runs the real handlers and Symfony's validator with WordPress stubbed, against a temp directory.

## Changelog

### 2.0.0

Security fix: anonymous file write and folder delete through the upload and submit handlers.

- **Breaking:** no default forms secret. Set `WORDPRESS_FORMS_SECRET` or the `forms_secret` option before updating, or every form submission is refused.
- **Breaking:** uploads need `formId`, and must match a file field of a published form, its extensions, size and file count.
- `id`, `key`, `name`, `uploadId` and submitted filenames can no longer leave `uploads/form-files/`.
- Executable extensions (`php`, `phtml`, `phar`, …) are refused anywhere in a filename.
- Upload folders are created with mode `0755`, not `0777`, and only after every check.
- A missing uploaded file is a field error, not a fatal error.
- The secret is compared with `hash_equals()`.
- Refusal messages list the extensions the field really accepts: the allowlist, narrowed by `accept`. An extension in `accept` but off the allowlist (`pptx`, `webp`, `zip`…) is refused.
- File links in the notification email are percent-encoded, so names with `#`, `?` or `%` open the right file.
- French translations for the new messages.
