import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/features/water_bench/presentation/sensor_diagnostic_panel.dart';

void main(){
  testWidgets('raw values expire and are not calibrated',(tester) async {
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SensorDiagnosticPanel(load:() async=> {
      'schema':1,'source':'slave_adc1','quality':'uncalibrated_diagnostic','calibrated':false,
      'fresh':true,'ageMs':100,'phPinMv':1385,'tdsPinMv':54,'rtdRaw':27600,'rtdFault':0,
    }))));
    await tester.tap(find.text('Tải chẩn đoán'));await tester.pump();
    expect(find.text('pH ADC (mV): 1385'),findsOneWidget);
    await tester.pump(const Duration(seconds:3));
    expect(find.text('pH ADC (mV): —'),findsOneWidget);
  });
}
