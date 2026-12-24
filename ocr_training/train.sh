P="/c/Program Files/Tesseract-OCR"
python -X utf8 ../tools3/stretch.py || exit 1
"$P/lstmtraining.exe" --stop_training --continue_from ck4/ara_checkpoint --traineddata lang/ara/ara.traineddata --model_output p4.traineddata; "$P/combine_tessdata.exe" -e p4.traineddata p4.lstm
mkdir -p ck5; exec "$P/lstmtraining.exe" --model_output ck5/ara --continue_from p4.lstm --traineddata lang/ara/ara.traineddata --train_listfile train5.txt --learning_rate 0.0002 --max_iterations 60000 --target_error_rate 0.05 --debug_interval 0
