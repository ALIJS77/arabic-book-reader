P="/c/Program Files/Tesseract-OCR"
for p in 0 1 2 3; do TH=2 python -X utf8 ../tools3/gen8.py $p 4 & done; wait
R="shuf --random-source=train3.txt"
{ cat data8[0-3].list; cat data6[0-3].list | $R -n 1500; grep -E '[\\/]s[0-9]_' train5.txt | $R -n 700; } | tr -d '\r' | $R > train8.txt; wc -l train8.txt
"$P/lstmtraining.exe" --stop_training --continue_from ck6/ara_checkpoint --traineddata lang/ara/ara.traineddata --model_output p7.traineddata; "$P/combine_tessdata.exe" -e p7.traineddata p7.lstm
mkdir -p ck8; exec "$P/lstmtraining.exe" --model_output ck8/ara --continue_from p7.lstm --traineddata lang/ara/ara.traineddata --train_listfile train8.txt --learning_rate 0.0001 --max_iterations 60000 --target_error_rate 0.05 --debug_interval 0
