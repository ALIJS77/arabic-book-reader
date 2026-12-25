cd "$(dirname "$0")"
bash train13.sh Q ckK/ara_checkpoint trainQ.txt 0.0001 24000 8000 16000 24000 > roundQ.log 2>&1 &
bash train12.sh P ckO/ara_checkpoint trainP.txt 0.00005 24000 8000 16000 24000
wait
echo ALLDONE
