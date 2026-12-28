#!/usr/bin/env bash
# Trivy, the vulnerability scan of images. Needs Docker. Also runnable locally.
#
#   ci/scan.sh IMAGE...
#
# Fails when an image has a CRITICAL vulnerability with a fix available (a rebuild
# or an upgrade removes it). The HIGH and CRITICAL ones, fixable or not, are listed:
# in the job summary on GitHub Actions. .trivyignore.yaml lists the accepted ones.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Pinned by digest: the trivy images and trivy-action were compromised in March 2026.
TRIVY=aquasec/trivy:0.77.0@sha256:6c905f47039ccead7e05e9c452b9a880e02d5a410d7eb6b70fa71fd9f7f54a36
cache=${TRIVY_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/trivy}
mkdir -p "$cache"
summary=${GITHUB_STEP_SUMMARY:-/dev/stdout}
ignore=()
[[ -f .trivyignore.yaml ]] && ignore=(-v "$PWD/.trivyignore.yaml:/.trivyignore.yaml:ro" --env TRIVY_IGNOREFILE=/.trivyignore.yaml)

failed=0
for image in "$@"; do
    printf '\n\033[1;32m==> trivy: %s\033[0m\n' "$image"
    report=$(docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v "$cache:/root/.cache/trivy" \
        "${ignore[@]}" "$TRIVY" image -q --scanners vuln --severity HIGH,CRITICAL --format json "$image")
    rows=$(jq -r '[.Results[]? as $r | $r.Vulnerabilities[]? | {target: $r.Target, id: .VulnerabilityID,
                pkg: .PkgName, have: .InstalledVersion, fix: (.FixedVersion // ""), sev: .Severity}]
              | unique_by([.id, .pkg]) | sort_by(.sev != "CRITICAL", .fix == "", .pkg)' <<< "$report")
    crit_fixable=$(jq '[.[] | select(.sev == "CRITICAL" and .fix != "")] | length' <<< "$rows")
    {
        echo "### $image"
        jq -r '"\(map(select(.sev=="CRITICAL"))|length) critical (\(map(select(.sev=="CRITICAL" and .fix!=""))|length) fixable), \(map(select(.sev=="HIGH"))|length) high (\(map(select(.sev=="HIGH" and .fix!=""))|length) fixable)"' <<< "$rows"
        if [[ $(jq length <<< "$rows") -gt 0 ]]; then
            echo
            echo "| severity | vulnerability | package | installed | fixed in |"
            echo "|---|---|---|---|---|"
            jq -r '.[0:200][] | "| \(.sev) | \(.id) | \(.pkg) | \(.have) | \(.fix) |"' <<< "$rows"
        fi
        echo
    } >> "$summary"
    if [[ $crit_fixable -gt 0 ]]; then
        echo "$image: $crit_fixable CRITICAL vulnerabilities with a fix available"
        failed=1
    else
        echo "ok (no fixable CRITICAL)"
    fi
done
exit "$failed"
