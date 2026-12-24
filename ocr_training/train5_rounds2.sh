cd "$(dirname "$0")"
R="shuf --random-source=train3.txt"; { cat datan3[0-2].list datan40.list; cat datav[01].list | $R -n 3500; $R -n 8000 train8.txt; } | tr -d '\r' | $R > trainD.txt; wc -l trainD.txt
bash train10.sh D ckC/ara_checkpoint trainD.txt 0.0001 24000 8000 16000 24000
bash train10.sh E ckD/ara_checkpoint trainD.txt 0.00002 12000 4000 8000 12000
echo ALLDONE
