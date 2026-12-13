#!/bin/bash
#
# Finds a valid code-signing identity belonging to the requested Apple team.
set -euo pipefail

TEAM="${1:?Apple team ID required}"
identities="$(security find-identity -v -p codesigning)"
matches=()

while IFS= read -r line; do
    if [[ "$line" =~ ^[[:space:]]*[0-9]+\)[[:space:]]+([A-F0-9]{40})[[:space:]]+\"(.*)\"$ ]]; then
        hash="${BASH_REMATCH[1]}"
        name="${BASH_REMATCH[2]}"
        case "$name" in
            "Apple Development: "* | "Developer ID Application: "*) ;;
            *) continue ;;
        esac

        certificates="$(security find-certificate -a -p -c "$name")"
        certificate=""
        while IFS= read -r cert_line; do
            certificate+="${cert_line}"$'\n'
            if [[ "$cert_line" == "-----END CERTIFICATE-----" ]]; then
                details="$(printf '%s' "$certificate" | openssl x509 -noout -fingerprint -sha1 -subject -nameopt RFC2253)"
                fingerprint="$(printf '%s\n' "$details" | sed -n 's/^[^=]*Fingerprint=//p' | tr -d ':')"
                subject="$(printf '%s\n' "$details" | sed -n 's/^subject=//p')"
                if [[ "$fingerprint" == "$hash" && ",$subject," == *",OU=$TEAM,"* ]]; then
                    matches+=("$hash")
                    break
                fi
                certificate=""
            fi
        done <<< "$certificates"
    fi
done <<< "$identities"

if [[ ${#matches[@]} -eq 1 ]]; then
    printf '%s\n' "${matches[0]}"
elif [[ ${#matches[@]} -eq 0 ]]; then
    echo "No valid Apple Development or Developer ID Application identity found for team $TEAM." >&2
    exit 1
else
    echo "Multiple signing identities found for team $TEAM; set SIGN_IDENTITY to the desired identity." >&2
    exit 1
fi
