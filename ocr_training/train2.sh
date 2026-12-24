P="/c/Program Files/Tesseract-OCR"
R="shuf --random-source=train3.txt"
{ cat data60.list data61.list data62.list data63.list; grep -E '[\\/][qp][0-9]+_' train5.txt; grep -E '[\\/]s[0-9]_' train5.txt | $R -n 1500; } | tr -d '\r' | $R > train6.txt; wc -l train6.txt
"$P/lstmtraining.exe" --stop_training --continue_from ck5/ara_checkpoint --traineddata lang/ara/ara.traineddata --model_output p5.traineddata; "$P/combine_tessdata.exe" -e p5.traineddata p5.lstm
mkdir -p ck6; exec "$P/lstmtraining.exe" --model_output ck6/ara --continue_from p5.lstm --traineddata lang/ara/ara.traineddata --train_listfile train6.txt --learning_rate 0.0002 --max_iterations 60000 --target_error_rate 0.05 --debug_interval 0
