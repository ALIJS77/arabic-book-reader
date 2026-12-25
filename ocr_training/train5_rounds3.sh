cd "$(dirname "$0")"
for p in 0 1 2 3; do TH=2 nice python -X utf8 ../tools3/gennb.py $p 4 datan5 huq,hik,tuh,sir,nah & done; wait
R="shuf --random-source=train3.txt"; { cat datan5[0-3].list; cat datav[01].list | $R -n 3500; $R -n 8000 train8.txt; } | tr -d '\r' | $R > trainF.txt; wc -l trainF.txt
bash train10.sh F ckE/ara_checkpoint trainF.txt 0.0001 36000 12000 24000 36000
bash train10.sh G ckF/ara_checkpoint trainF.txt 0.00002 14000 5000 10000 14000
echo ALLDONE
