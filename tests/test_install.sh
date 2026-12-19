#!/bin/bash
# Check both install paths without fetching anything or running as root.
set -euo pipefail
cd "$(dirname "$0")/.."
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
cp install.sh "$dir/"
cd "$dir"
export PATH="$dir:$PATH"

cat > sudo <<'EOF'
#!/bin/bash
test "$2" = install && test -x "$1" && echo "$1" > target
EOF
cat > curl <<'EOF'
#!/bin/bash
set -e
test "$2" = https://raw.githubusercontent.com/imranhwafa/claudeffeine/master/claudeffeine
test "$3" = -o
printf '#!/bin/bash\necho "downloaded $1"\n' > "$4"
EOF
printf '#!/bin/bash\necho "local $1"\n' > claudeffeine
chmod +x sudo curl claudeffeine

bash ./install.sh | grep -x 'local status'
test "$(cat target)" = "$dir/claudeffeine"
# The piped installer must ignore a same-named file in the current directory.
bash < install.sh | grep -x 'downloaded status'
test ! -e "$(cat target)"
echo 'PASS: local and piped installers'
