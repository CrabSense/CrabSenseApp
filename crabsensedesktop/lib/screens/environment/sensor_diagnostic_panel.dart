import 'dart:async';
import 'package:flutter/material.dart';

/// Explicit read-only snapshot; never treated as a calibrated measurement.
class SensorDiagnosticPanel extends StatefulWidget {
  const SensorDiagnosticPanel({super.key, required this.load});
  final Future<Map<String,dynamic>> Function() load;
  @override
  State<SensorDiagnosticPanel> createState()=>_SensorDiagnosticPanelState();
}
class _SensorDiagnosticPanelState extends State<SensorDiagnosticPanel> {
  Map<String,dynamic>? _data;
  bool _busy=false;
  String _status='Chưa tải dữ liệu';
  Timer? _expiry;
  int _generation=0;
  Future<void> _read() async {
    final n=++_generation,clock=Stopwatch()..start();
    _expiry?.cancel();
    setState((){_busy=true;_data=null;_status='Đang tải';});
    try {
      final d=await widget.load();
      if(!mounted||n!=_generation)return;
      final age=d['ageMs'];
      final valid=d['schema']==1&&d['source']=='slave_adc1'&&d['quality']=='uncalibrated_diagnostic'&&
        d['calibrated']==false&&d['ph']==null&&d['tdsPpm']==null&&d['temperatureC']==null&&
        d['fresh']==true&&age is int&&age>=0&&age<3000;
      final remaining=valid?3000-(age as int)-clock.elapsedMilliseconds:0;
      if(remaining<=0){setState(()=>_status='Chưa có dữ liệu mới hoặc đã hết hạn');return;}
      int? raw(String k,int max){final v=d[k];return v is int&&v>=0&&v<=max?v:null;}
      setState((){_status='Ảnh chụp dữ liệu chẩn đoán';_data={
        'phPinMv':raw('phPinMv',2999),'tdsPinMv':raw('tdsPinMv',2999),
        'rtdRaw':raw('rtdRaw',32767),'rtdFault':raw('rtdFault',255),
      };});
      _expiry=Timer(Duration(milliseconds:remaining),(){
        if(mounted&&n==_generation)setState((){_data=null;_status='Dữ liệu đã hết hạn';});
      });
    }catch(_){if(mounted&&n==_generation)setState(()=>_status='Không tải được chẩn đoán');}
    finally{if(mounted&&n==_generation)setState(()=>_busy=false);}
  }
  @override
  void dispose(){++_generation;_expiry?.cancel();super.dispose();}
  @override
  Widget build(BuildContext context)=>Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(
    crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('Chẩn đoán cảm biến WaterBench',style:Theme.of(context).textTheme.titleMedium),
      const Text('RAW chưa hiệu chuẩn — không phải pH, ppm hay °C.'),
      Text(_status),
      Text('pH ADC (mV): ${_data?['phPinMv']??"—"}'),
      Text('TDS ADC (mV): ${_data?['tdsPinMv']??"—"}'),
      Text('RTD RAW: ${_data?['rtdRaw']??"—"}'),
      Text('RTD fault: ${_data?['rtdFault']??"—"}'),
      OutlinedButton(onPressed:_busy?null:_read,child:const Text('Tải chẩn đoán')),
    ])));
}
