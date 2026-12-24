P="/c/Program Files/Tesseract-OCR"
R="shuf --random-source=train3.txt"
{ cat data40.list data41.list data42.list data43.list; grep -E '[\\/]s[0-9]_' train3.txt | $R -n 2600; grep -E '[\\/]p[0-9]+_' train3.txt | $R -n 1400; } | tr -d '\r' | $R > train4.txt; wc -l train4.txt
c=$(ls -t ck3/ara_*_*.checkpoint | head -1); echo from $c
"$P/lstmtraining.exe" --stop_training --continue_from $c --traineddata lang/ara/ara.traineddata --model_output p3.traineddata; "$P/combine_tessdata.exe" -e p3.traineddata p3.lstm
mkdir -p ck4; exec "$P/lstmtraining.exe" --model_output ck4/ara --continue_from p3.lstm --traineddata lang/ara/ara.traineddata --train_listfile train4.txt --learning_rate 0.0001 --max_iterations 40000 --target_error_rate 0.05 --debug_interval 0
