cd "$(dirname "$0")"
bash train13.sh O ckL/ara_checkpoint trainO.txt 0.0001 24000 8000 16000 24000 > roundO.log 2>&1 &
bash train12.sh N ckK/ara_checkpoint trainN.txt 0.0001 24000 8000 16000 24000
wait
echo ALLDONE
