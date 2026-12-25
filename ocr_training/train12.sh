# args: name, base checkpoint, list file, learning rate, target, points..., -- one round with self measuring on all test pages
N=$1; BASE=$2; LIST=$3; LR=$4; TARGET=$5; shift 5; P="/c/Program Files/Tesseract-OCR"
"$P/lstmtraining.exe" --stop_training --continue_from $BASE --traineddata lang/ara/ara.traineddata --model_output p$N.traineddata; "$P/combine_tessdata.exe" -e p$N.traineddata p$N.lstm
mkdir -p ck$N
python ../tools3/state.py step=train "title=${TITLE:-تدريب الكتب الجديدة} ($N)" target=$TARGET "run_dir=$(cygpath -m $PWD/ck$N)" "log=$(cygpath -m $PWD/train$N.log)" started=$(date +%s) needs=power next_measure=$1
"$P/lstmtraining.exe" --model_output ck$N/ara --continue_from p$N.lstm --traineddata lang/ara/ara.traineddata --train_listfile $LIST --learning_rate $LR --max_iterations $TARGET --target_error_rate 0.01 --debug_interval 0 > train$N.log 2>&1 & T=$!
it(){ python -c "import struct;f=open('ck$N/ara_checkpoint','rb');f.seek(34942643);print(struct.unpack('<i',f.read(4))[0])" 2>/dev/null || echo 0; }
for k in "$@"; do
  python ../tools3/state.py next_measure=$k
  while [ "$(it)" -lt $k ] && kill -0 $T 2>/dev/null; do sleep 10; done
  i=$(it); M=$N-$k; mkdir -p ../td/$M; cp ck$N/ara_checkpoint ../td/$M/ck
  "$P/lstmtraining.exe" --stop_training --convert_to_int --continue_from ../td/$M/ck --traineddata lang/ara/ara.traineddata --model_output ../td/$M/ara.traineddata >/dev/null 2>&1; rm -f ../td/$M/ck
  echo "== $M iter $i $(date +%T)"; python -X utf8 ../tools3/measure.py $M $i "$N" | grep '^p'; python -X utf8 ../tools3/nbev.py $M 1.4; python -X utf8 ../tools3/nbev.py $M 1.4 -2; python -X utf8 ../tools3/nbev.py $M 1.4 -3
done
wait $T; echo done
