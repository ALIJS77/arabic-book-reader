# last phase: small steps, so the model settles; measures itself on the way
P="/c/Program Files/Tesseract-OCR"; TARGET=10000
"$P/lstmtraining.exe" --stop_training --continue_from ck8/ara_checkpoint --traineddata lang/ara/ara.traineddata --model_output p8.traineddata; "$P/combine_tessdata.exe" -e p8.traineddata p8.lstm
mkdir -p ck9
python ../tools3/state.py step=train "title=المرحلة الأخيرة: تثبيت النموذج" target=$TARGET "run_dir=$(cygpath -m $PWD/ck9)" "log=$(cygpath -m $PWD/train9.log)" started=$(date +%s) needs=power next_measure=2000
"$P/lstmtraining.exe" --model_output ck9/ara --continue_from p8.lstm --traineddata lang/ara/ara.traineddata --train_listfile train8.txt --learning_rate 0.00002 --max_iterations $TARGET --target_error_rate 0.01 --debug_interval 0 & T=$!
it(){ python -c "import struct;f=open('ck9/ara_checkpoint','rb');f.seek(34942643);print(struct.unpack('<i',f.read(4))[0])" 2>/dev/null || echo 0; }
for k in 2000 4000 6000 8000 10000; do
  python ../tools3/state.py next_measure=$k
  while [ "$(it)" -lt $k ] && kill -0 $T 2>/dev/null; do sleep 10; done
  i=$(it); mkdir -p ../td/s$k; cp ck9/ara_checkpoint ../td/s$k/ck
  "$P/lstmtraining.exe" --stop_training --convert_to_int --continue_from ../td/s$k/ck --traineddata lang/ara/ara.traineddata --model_output ../td/s$k/ara.traineddata; rm -f ../td/s$k/ck
  python -X utf8 ../tools3/measure.py s$k $i final
done
wait $T; python ../tools3/state.py step=choose next_measure=0 "title=خلص التدريب، باقي اختيار أحسن نموذج"
