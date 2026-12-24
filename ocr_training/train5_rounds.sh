cd "$(dirname "$0")"; O=$1
for p in 0 1 2; do TH=2 nice python -X utf8 ../tools3/gennb.py $p 3 datan2 huq,hik,tuh,sir,nah & done; wait
until grep -q '^done' $O; do sleep 5; done
R="shuf --random-source=train3.txt"; { cat datan2[0-2].list; cat datav[01].list | $R -n 3500; $R -n 7000 train8.txt; } | tr -d '\r' | $R > trainB.txt; wc -l trainB.txt
bash train10.sh B ckA/ara_checkpoint trainB.txt 0.0001 12000 6000 12000
bash train10.sh C ckB/ara_checkpoint trainB.txt 0.00002 12000 4000 8000 12000
echo ALLDONE
