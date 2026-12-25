cd "$(dirname "$0")"
export TITLE="الجولة الرابعة: أخطاء مصلّحة"
bash train13.sh S ckQ/ara_checkpoint trainS.txt 0.00005 24000 8000 16000 24000 > roundS.log 2>&1 &
bash train12.sh R ckP/ara_checkpoint trainR.txt 0.00003 24000 8000 16000 24000
wait
echo ALLDONE
