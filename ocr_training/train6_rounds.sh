cd "$(dirname "$0")"
bash train6.sh J ckD/ara_checkpoint trainJ.txt 0.0001 30000 15000 30000 > roundJ.log 2>&1 &
bash train6.sh H ckF/ara_checkpoint trainH.txt 0.0001 30000 6000 15000 30000
wait
bash train6.sh I ckH/ara_checkpoint trainH.txt 0.00002 12000 6000 12000
echo ALLDONE
