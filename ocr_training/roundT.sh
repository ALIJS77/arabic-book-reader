cd "$(dirname "$0")"
export TITLE="الجولة الخامسة: ٪ والحركات"
python ../tools3/awake.py 5 & A=$!
bash train13.sh U ckS/ara_checkpoint trainU.txt 0.00005 24000 8000 16000 24000 > roundU.log 2>&1 & B=$!
bash train12.sh T ckR/ara_checkpoint trainT.txt 0.00004 24000 8000 16000 24000
wait $B; touch ../nb/awake.stop
echo ALLDONE
