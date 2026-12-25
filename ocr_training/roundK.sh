cd "$(dirname "$0")"
bash train11.sh L ckH/ara_checkpoint trainL.txt 0.0001 24000 8000 16000 24000 > roundL.log 2>&1 &
bash train10.sh K ckJ/ara_checkpoint trainK.txt 0.0001 24000 8000 16000 24000
wait
bash train10.sh M ckL/ara_checkpoint trainL.txt 0.00002 10000 5000 10000
echo ALLDONE
