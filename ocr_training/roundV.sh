cd "$(dirname "$0")"
export TITLE="الجولة السادسة: الأخطاء الباقية وهوامش نهج البلاغة"
python ../tools3/awake.py 6 & 
bash train13.sh W ckU/ara_checkpoint trainW.txt 0.00004 24000 8000 16000 24000 > roundW.log 2>&1 & B=$!
bash train12.sh V ckT/ara_checkpoint trainV.txt 0.00003 24000 8000 16000 24000
wait $B; touch ../nb/awake.stop
echo ALLDONE
