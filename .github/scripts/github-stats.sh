#!/bin/bash
# Sends this repository's public numbers, and its visits, to PostHog. Only totals: GitHub never says who visited.
# TRAFFIC_TOKEN may read visits (fine-grained, this repository only, "Administration: read"). Without it, visits are left out.
# DRY_RUN=1 prints the events and sends nothing.
set -euo pipefail

repo="${GITHUB_REPOSITORY:-arnabbagxd/Limity}"
# The same public key as in app/build-app.sh: it can only send events, not read them.
key="phc_BY8KXHZoWfYOhTpiyCexS5gg1sdVAHhF7WysMNMM1Cz"
now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

gh api "repos/$repo" > "$work/repo.json"
gh api "repos/$repo/releases" --paginate > "$work/releases.json"

# Installers only. The checksum files next to them are not downloads of the app.
jq -s --arg now "$now" --slurpfile repo "$work/repo.json" '
    [add[] | select(.draft | not) | {version: (.tag_name | ltrimstr("v")),
                                     downloads: ([.assets[] | select(.name | endswith(".dmg")) | .download_count] | add // 0)}] as $versions
    | [{event: "limity_github_totals", timestamp: $now,
        properties: {stars: $repo[0].stargazers_count, forks: $repo[0].forks_count, watchers: $repo[0].subscribers_count,
                     downloads: ([$versions[].downloads] | add // 0)}}]
      + [$versions[] | {event: "limity_github_release", timestamp: $now, properties: .}]
' "$work/releases.json" > "$work/totals.json"

echo '[]' > "$work/traffic.json"
failed=""
if [ -n "${TRAFFIC_TOKEN:-}" ]; then
    export GH_TOKEN="$TRAFFIC_TOKEN"
    if gh api "repos/$repo/traffic/views" > "$work/views.json" && gh api "repos/$repo/traffic/clones" > "$work/clones.json" \
        && gh api "repos/$repo/traffic/popular/referrers" > "$work/referrers.json"; then
        # GitHub keeps 14 days. All of them are sent each time, so a missed run leaves no gap.
        # The charts use the highest number for each day, so a day sent twice is not counted twice.
        jq -n --arg now "$now" --slurpfile v "$work/views.json" --slurpfile c "$work/clones.json" --slurpfile r "$work/referrers.json" '
            ([$v[0].views[] | {day: .timestamp[:10], views: .count, visitors: .uniques}]
             + [$c[0].clones[] | {day: .timestamp[:10], clones: .count, cloners: .uniques}]
             | group_by(.day) | map({views: 0, visitors: 0, clones: 0, cloners: 0} + add)
             | map({event: "limity_github_day", timestamp: (.day + "T00:00:00Z"), properties: .}))
            + [$r[0][] | {event: "limity_github_referrer", timestamp: $now,
                          properties: {source: .referrer, views: .count, visitors: .uniques}}]
        ' > "$work/traffic.json"
    else
        failed="Could not read visits. TRAFFIC_TOKEN may have expired."
    fi
else
    echo "::notice::No TRAFFIC_TOKEN, so visits were left out."
fi

jq -s --arg key "$key" '{api_key: $key, batch: (add | map(.properties += {
    distinct_id: "limity-github", "$process_person_profile": false, "$geoip_disable": true, "$ip": "0.0.0.0", "$lib": "limity-github"}))}' \
    "$work/totals.json" "$work/traffic.json" > "$work/body.json"

if [ -n "${DRY_RUN:-}" ]; then
    jq -c '.batch[] | [.event, .timestamp, (.properties | del(.distinct_id) | with_entries(select(.key | startswith("$") | not)))]' "$work/body.json"
else
    curl -fsS --retry 3 -H "Content-Type: application/json" --data @"$work/body.json" https://us.i.posthog.com/batch/ > /dev/null
    echo "Sent $(jq '.batch | length' "$work/body.json") events."
fi
if [ -n "$failed" ]; then echo "::error::$failed"; exit 1; fi
