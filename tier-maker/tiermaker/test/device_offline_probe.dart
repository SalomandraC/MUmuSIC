import 'package:flutter/widgets.dart';
import 'package:mumusic/core/audio/voice_command.dart';
import 'package:mumusic/home/domain/model/downloaded_track_model.dart';

void main() async {
 WidgetsFlutterBinding.ensureInitialized();
 runApp(const SizedBox());
 final tracks=[for(final name in ['404 Heart','Moonlight','Sunshine'])DownloadedTrack(filePath:name,fileName:name,trackName:name,artistName:'Tester')];
 for(final item in [('play four hundred four heart',SearchMode.auto),('play 404 hart',SearchMode.auto),('play moonlight',SearchMode.phone)]){
 final t=Stopwatch()..start();
 try{
 final result=await VoiceCommand.run(item.$1,mode:item.$2,catalog:tracks,play:false,onStatus:(s)=>print('MU_OFFLINE_STEP $s'));
 print('MU_OFFLINE_RESULT ${item.$1} ${t.elapsedMilliseconds} ms $result');
 }catch(e){print('MU_OFFLINE_FAILURE $e');}
 }
 print('MU_OFFLINE_DONE');
}
