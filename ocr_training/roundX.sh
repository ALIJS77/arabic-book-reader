cd "$(dirname "$0")"
export TITLE="الجولة السابعة: الآيات القرآنية"
bash train13.sh Y ckT/ara_checkpoint trainY.txt 0.00004 24000 8000 16000 24000 > roundY.log 2>&1 & B=$!
bash train12.sh X ckV/ara_checkpoint trainX.txt 0.00003 24000 8000 16000 24000
wait $B; touch ../nb/awake.stop
echo ALLDONE
