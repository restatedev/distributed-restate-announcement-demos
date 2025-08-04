set -euo pipefail

bucket=$1
export bucket

parallelism=8

echo "Checking all snapshots in $bucket have replicated..."
echo ""

getLatestSnapshot() {
    echo "getLatestSnapshot ${1}" > /dev/stderr

    checkFileReplicationStatus "${1}latest.json"
    aws s3 cp "s3://$bucket/${1}latest.json" - | jq -r "\"${1}\" + .path"
}

getSnapshotFiles() {
    echo "getSnapshotFiles ${1}" > /dev/stderr

    checkFileReplicationStatus "${1}/metadata.json"
    aws s3 cp "s3://$bucket/${1}/metadata.json" - | jq -r ".files[] | \"${1}\" + .name"
}

checkFileReplicationStatus() {
    echo "checkFileReplicationStatus ${1}" > /dev/stderr

    status=$(aws s3api head-object  --bucket $bucket --key "$1" | jq -r ".ReplicationStatus")
    case $status in
      REPLICA | COMPLETED)
        echo "${1}=${status}" > /dev/stderr
        ;;

      *)
        echo "${1}: Invalid replication status ${status}" > /dev/stderr
        exit 1
        ;;
    esac
}

export -f getLatestSnapshot getSnapshotFiles checkFileReplicationStatus

aws s3api list-objects --bucket $bucket --prefix snapshots/ --delimiter / | \
    jq -r '.CommonPrefixes[].Prefix' | \
    xargs -I% -n1 -P$parallelism bash -c 'set -euo pipefail; getLatestSnapshot %' | \
    xargs -I% -n1 -P$parallelism bash -c 'set -euo pipefail; getSnapshotFiles %' | \
    xargs -I% -n1 -P$parallelism bash -c 'set -euo pipefail; checkFileReplicationStatus %'


echo ""
echo "All snapshots are replicated"
