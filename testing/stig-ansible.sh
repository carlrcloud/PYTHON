###########################
sudo mkdir -p /var/log/ami-build

set -o pipefail

sudo ansible-playbook -i "localhost," -c local stig.yml \
    2>&1 | sudo tee /var/log/ami-build/stig-ansible.log

ANSIBLE_STATUS=$?

echo "$ANSIBLE_STATUS" | sudo tee /var/log/ami-build/stig-exit-code

exit "$ANSIBLE_STATUS"

#########################
# Validate STIG Ansible playbook execution

STIG_LOG="/var/log/ami-build/stig-ansible.log"
STIG_STATUS="/var/log/ami-build/stig-exit-code"

if [[ -s "$STIG_LOG" && -f "$STIG_STATUS" ]]; then

    ANSIBLE_STATUS=$(cat "$STIG_STATUS")

    if [[ "$ANSIBLE_STATUS" == "0" ]] &&
       grep -q "PLAY RECAP" "$STIG_LOG"; then

        check_status 0 "Security: STIG Ansible playbook completed successfully"

    else

        check_status 1 "Security: STIG Ansible playbook execution failed"

    fi

    echo "" >> "$LOG_FILE"
    echo "STIG Ansible Execution Summary" >> "$LOG_FILE"
    echo "----------------------------------------" >> "$LOG_FILE"

    sed -n '/^PLAY RECAP/,$p' "$STIG_LOG" >> "$LOG_FILE"

    echo "" >> "$LOG_FILE"

else

    check_status 1 "Security: STIG Ansible execution report is missing"

fi

############ Create directory for STIG execution evidence
sudo mkdir -p /var/log/ami-build || exit 1

# Enable pipeline failure detection
set -o pipefail

# Execute STIG Ansible playbook and capture output
ANSIBLE_STATUS=0

sudo env ANSIBLE_NOCOLOR=1 \
    ansible-playbook -i "localhost," -c local stig.yml \
    2>&1 | sudo tee /var/log/ami-build/stig-ansible.log \
    || ANSIBLE_STATUS=$?

# Save execution status
echo "$ANSIBLE_STATUS" | \
    sudo tee /var/log/ami-build/stig-exit-code || exit 1

# Fail the build if the playbook or logging failed
if [[ "$ANSIBLE_STATUS" -ne 0 ]]; then
    echo "STIG Ansible playbook execution failed"
    exit 1
fi

echo "STIG Ansible playbook completed successfully"


############


# ==============================================
# STIG Ansible Playbook Validation
# ==============================================

STIG_LOG="/var/log/ami-build/stig-ansible.log"
STIG_STATUS="/var/log/ami-build/stig-exit-code"

echo "" >> "$LOG_FILE"
echo "SECURITY HARDENING VALIDATION" >> "$LOG_FILE"
echo "========================================" >> "$LOG_FILE"

if [[ -s "$STIG_LOG" && -s "$STIG_STATUS" ]]; then

    ANSIBLE_STATUS=$(cat "$STIG_STATUS")

    # Verify successful playbook execution and recap
    if [[ "$ANSIBLE_STATUS" == "0" ]] &&
       grep -q "^PLAY RECAP" "$STIG_LOG" &&
       grep -Eq 'ok=[0-9]+.*failed=[0-9]+' "$STIG_LOG"; then

        check_status 0 \
            "Security: STIG Ansible playbook completed successfully"

    else

        check_status 1 \
            "Security: STIG Ansible playbook execution failed or recap is missing"

    fi

    # Append formatted Ansible execution summary
    echo "" >> "$LOG_FILE"
    echo "STIG Ansible Execution Summary" >> "$LOG_FILE"
    echo "----------------------------------------" >> "$LOG_FILE"

    awk '
    /^PLAY RECAP/ { recap=1; next }

    recap && /ok=/ {
        printf "%-20s%s\n", "Host:", $1

        for (i=2; i<=NF; i++) {
            if ($i ~ /=/) {
                split($i, a, "=")
                label = a[1]

                if (label == "ok")
                    label = "successful"

                label = toupper(substr(label,1,1)) substr(label,2)

                printf "%-20s%s\n", label ":", a[2]
            }
        }
    }
    ' "$STIG_LOG" >> "$LOG_FILE"

    echo "----------------------------------------" >> "$LOG_FILE"

else

    check_status 1 \
        "Security: STIG Ansible execution evidence is missing"

fi

echo "" >> "$LOG_FILE"


##########

# Upload validation report to S3
aws s3 cp "$LOG_FILE" \
    "s3://$S3_BUCKET/validation-reports/$AMI_ID/" \
    || exit 1

# Publish validation report to SNS
aws sns publish \
    --topic-arn "$IMAGEBUILDER_TOPIC_ARN" \
    --subject "AMI Validation Report" \
    --message "file://$LOG_FILE" \
    --message-attributes 'Source={DataType=String,StringValue=AMI_VALIDATION}' \
    || exit 1

# Fail the test phase if any validation check failed
if grep -Eq '^[[:blank:]]*\[[[:blank:]]*FAIL[[:blank:]]*\]' "$LOG_FILE"; then
    exit 1
fi

exit 0



