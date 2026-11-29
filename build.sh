#!/bin/bash
# Build script for policyengine-docs
# Clones JB2 docs from multiple repos and builds them into a unified site

set -euo pipefail

# Keep tools, clones and incomplete output in a directory owned by this run.
repo_root=$(cd "$(dirname "$0")" && pwd)
build_dir=$(mktemp -d "$repo_root/.docs-build.XXXXXX")
trap 'rm -rf "$build_dir"' EXIT
mkdir -p "$build_dir/output" "$build_dir/sources"

# Install the qualified CLI locally, without changing global tools.
npm install --prefix "$build_dir/tools" --no-audit --no-fund mystmd@1.7.1
myst="$build_dir/tools/node_modules/.bin/myst"
myst_version=$("$myst" --version)

# The default book-theme tracks main, which no longer supports MyST 1.7.1.
book_theme_url=https://github.com/jupyter-book/myst-theme/releases/download/myst-to-react%401.4.1/book-theme.zip
"$myst" templates download --site "$book_theme_url" "$build_dir/book-theme"
test -f "$build_dir/book-theme/template.yml"

# List of repos with JB2 docs (repo:docs_path:output_name)
REPOS=(
  "PolicyEngine/spm-calculator:docs:spm-calculator"
  "PolicyEngine/microdf:docs:microdf"
  "PolicyEngine/policyengine-uk-data:docs:policyengine-uk-data"
)

# Clone and build each repo's docs
for entry in "${REPOS[@]}"; do
  IFS=':' read -r repo docs_path output_name <<< "$entry"
  echo "Building $repo..."

  source_dir="$build_dir/sources/$output_name"
  source_url="https://github.com/$repo.git"
  if [[ "$output_name" == policyengine-uk-data ]]; then
    # The legacy docs do not need any of the repository's dataset files.
    git clone --depth 1 --filter=blob:none --no-checkout "$source_url" "$source_dir"
    git -C "$source_dir" sparse-checkout set --no-cone "/$docs_path/"
    git -C "$source_dir" checkout --quiet
  else
    git clone --depth 1 "$source_url" "$source_dir"
  fi
  source_commit=$(git -C "$source_dir" rev-parse HEAD)
  printf '%s\t%s\t%s\t%s\n' "$repo" "$docs_path" "$output_name" "$source_commit" >> "$build_dir/sources.tsv"

  # Build docs
  (
    cd "$source_dir/$docs_path"
    # Seed the cache MyST uses for the named book-theme in each source config.
    mkdir -p _build/templates/site/myst
    cp -r "$build_dir/book-theme" _build/templates/site/myst/
    BASE_URL="/$output_name" "$myst" build --html
  )

  # This destination is new for every run, so cp cannot nest stale output.
  cp -r "$source_dir/$docs_path/_build/html" "$build_dir/output/$output_name"
done

# Create index page
cat > "$build_dir/output/index.html" << 'EOF'
<!DOCTYPE html>
<html>
<head>
  <title>PolicyEngine Documentation</title>
  <style>
    body { font-family: Inter, sans-serif; max-width: 800px; margin: 50px auto; padding: 20px; }
    h1 { color: #319795; }
    ul { list-style: none; padding: 0; }
    li { margin: 15px 0; }
    a { color: #319795; text-decoration: none; font-size: 18px; }
    a:hover { text-decoration: underline; }
    .desc { color: #666; font-size: 14px; margin-top: 5px; }
  </style>
</head>
<body>
  <h1>PolicyEngine Documentation</h1>
  <ul>
    <li>
      <a href="https://microcosm.institute/">Microcosm</a>
      <div class="desc">Microdata methodology and releases</div>
    </li>
    <li>
      <a href="/spm-calculator/">SPM Calculator</a>
      <div class="desc">Calculate Supplemental Poverty Measure thresholds</div>
    </li>
    <li>
      <a href="/microdf/">microdf</a>
      <div class="desc">Weighted pandas DataFrames for survey microdata analysis</div>
    </li>
    <li>
      <a href="/policyengine-uk-data/">Legacy UK microdata</a>
      <div class="desc">PolicyEngine UK data sources, methodology and validation</div>
    </li>
  </ul>
</body>
</html>
EOF

node "$repo_root/scripts/write-source-manifest.mjs" "$repo_root" "$build_dir" "$myst_version"
for entry in "${REPOS[@]}"; do
  IFS=':' read -r repo docs_path output_name <<< "$entry"
  node "$repo_root/scripts/check-site-links.mjs" "$build_dir/output" "$output_name"
done

# Replace only generated site directories after every build and check succeeds.
mkdir -p "$repo_root/dist"
for entry in "${REPOS[@]}"; do
  IFS=':' read -r repo docs_path output_name <<< "$entry"
  rm -rf "$repo_root/dist/$output_name"
  mv "$build_dir/output/$output_name" "$repo_root/dist/$output_name"
done
mv "$build_dir/output/index.html" "$repo_root/dist/index.html"
mv "$build_dir/output/source-manifest.json" "$repo_root/dist/source-manifest.json"

echo "Build complete! Output in dist/"
