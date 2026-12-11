#!/usr/bin/env bash
# Build a WordPress.org-ready zip. Staging under reactpress-blog/ so the
# archive root matches the theme slug; pack.sh / docs / CI files stay out.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")" && pwd)"
THEME_NAME="reactpress-blog"
DIST="$REPO_ROOT/dist"
ZIP="$DIST/${THEME_NAME}.zip"

if [[ ! -f "$REPO_ROOT/style.css" || ! -f "$REPO_ROOT/theme.json" ]]; then
	echo "Theme files not found at repo root (style.css / theme.json)." >&2
	exit 1
fi

# WordPress loads theme-bundled catalogs by locale, without the theme slug.
BUNDLED_CATALOGS=(vi zh_CN)
for PO in "$REPO_ROOT"/languages/*.po; do
	[[ -f "$PO" ]] || continue
	LOCALE="$(basename "$PO" .po)"
	case "$LOCALE" in vi|zh_CN) continue ;; esac
	BUNDLED_CATALOGS+=("$LOCALE")
done
for LOCALE in "${BUNDLED_CATALOGS[@]}"; do
	if [[ ! -f "$REPO_ROOT/languages/$LOCALE.mo" || ! -s "$REPO_ROOT/languages/$LOCALE.mo" ]]; then
		echo "ERROR: missing or empty languages/$LOCALE.mo" >&2
		exit 1
	fi
done

# Build and validate off to the side so a failure leaves the last good zip intact.
mkdir -p "$DIST"
STAGE="$(mktemp -d "$DIST/.reactpress-pack.XXXXXX")"
STAGE_THEME="$STAGE/$THEME_NAME"
STAGE_ZIP="$STAGE/$THEME_NAME.zip"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE_THEME"

# Copy theme files into a slug-named folder for the zip root.
rsync -a \
	--exclude '.git/' \
	--exclude '.github/' \
	--exclude '.DS_Store' \
	--exclude 'dist/' \
	--exclude '.ci-theme/' \
	--exclude '.wp-env.json' \
	--exclude '.wp-env/' \
	--exclude 'node_modules/' \
	--exclude 'pack.sh' \
	--exclude 'README.md' \
	--exclude 'SUBMIT.md' \
	--exclude '.gitignore' \
	"$REPO_ROOT/" "$STAGE_THEME/"

(
	cd "$STAGE"
	zip -r "$STAGE_ZIP" "$THEME_NAME"
)

LISTING="$(unzip -Z1 "$STAGE_ZIP")"
head -n 40 <<<"$LISTING"
echo
echo "Sanity checks:"
LEAKAGE_PATTERN='\.sh$|(^|/)SUBMIT\.md$|(^|/)\.gitignore$|(^|/)\.github/|(^|/)\.wp-env(\.json|/)'
if grep -Eq "$LEAKAGE_PATTERN" <<<"$LISTING"; then
	echo "ERROR: package still contains scripts, docs, or development paths" >&2
	grep -E "$LEAKAGE_PATTERN" <<<"$LISTING" || true
	exit 1
fi
for REQUIRED_FILE in style.css theme.json readme.txt screenshot.png templates/index.html inc/setup.php; do
	if ! grep -Fxq "${THEME_NAME}/${REQUIRED_FILE}" <<<"$LISTING"; then
		echo "ERROR: package missing ${REQUIRED_FILE}" >&2
		exit 1
	fi
done
for LOCALE in "${BUNDLED_CATALOGS[@]}"; do
	if ! grep -Fxq "$THEME_NAME/languages/$LOCALE.mo" <<<"$LISTING"; then
		echo "ERROR: package missing languages/$LOCALE.mo" >&2
		exit 1
	fi
done

mv -f "$STAGE_ZIP" "$ZIP"
echo "Created: $ZIP"
echo "OK: zip root is ${THEME_NAME}/; required files and catalogs present; no dev-file leakage"
