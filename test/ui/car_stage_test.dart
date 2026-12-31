// 360° araç sahnesi: varlıklar, dönüş hedefleri, sıra ve hareketi azalt.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opento66/src/core/app_config.dart';
import 'package:opento66/src/theme/app_theme.dart';
import 'package:opento66/src/ui/appearance/car_catalog.dart';
import 'package:opento66/src/ui/car_pose.dart';
import 'package:opento66/src/widgets/car_stage.dart';

Widget _stage({
  CarModel model = CarModel.suv,
  CarPose pose = const CarPose(),
  bool charging = false,
  bool reduce = false,
}) => MaterialApp(
  theme: AppTheme.light(),
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduce),
    child: Center(
      child: CarStage(
        model: model,
        color: model.defaultColor,
        pose: pose,
        charging: charging,
      ),
    ),
  ),
);

CarStageState _state(WidgetTester t) =>
    t.state<CarStageState>(find.byType(CarStage));

Future<void> _run(WidgetTester t, int ms) async {
  for (var i = 0; i < ms; i += 20) {
    await t.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  test('her model ve renk için bütün kareler pakette', () {
    for (final m in CarModel.values) {
      final spec = CarStageSpec.of(m);
      for (final c in m.colors) {
        for (var i = 0; i < spec.spinFrames; i++) {
          expect(File(carSpinPath(m, c, i)).existsSync(), isTrue);
        }
        for (final clip in CarClip.values) {
          for (var i = 0; i <= clip.frames; i++) {
            final p = carClipPath(m, c, clip, i);
            expect(File(p).existsSync(), isTrue, reason: p);
          }
        }
        expect(
          File('pubspec.yaml').readAsStringSync(),
          contains('assets/car360/${m.id}/${c.id}/'),
        );
      }
    }
  });

  test('duruş yalnızca ilgili komutla değişir', () {
    final p = const CarPose()
        .after(CarCommand.doorOpen)
        .after(CarCommand.etgOpen);
    expect((p.doorsOpen, p.trunkOpen), (true, true));
    final q = p.after(CarCommand.doorClose);
    expect((q.locked, q.trunkOpen), (true, true));
    expect(q.after(CarCommand.etgClose).trunkOpen, isFalse);
  });

  for (final m in CarModel.values) {
    testWidgets('${m.id}: bagajda arkaya, şarjda yana döner', (tester) async {
      final spec = CarStageSpec.of(m);
      await tester.pumpWidget(_stage(model: m));
      expect(_state(tester).spinIndex, spec.front);

      await tester.pumpWidget(
        _stage(model: m, pose: const CarPose(trunkOpen: true)),
      );
      await _run(tester, 200);
      expect(_state(tester).openClip, isNull); // Önce döner.
      await _run(tester, 4500);
      expect(_state(tester).spinIndex, spec.rear);
      expect(_state(tester).openClip, CarClip.trunk);

      await tester.pumpWidget(_stage(model: m));
      await _run(tester, 4500);
      expect(_state(tester).spinIndex, spec.front);
      expect(_state(tester).openClip, isNull);
      expect(tester.hasRunningAnimations, isFalse);

      await tester.pumpWidget(_stage(model: m, charging: true));
      await _run(tester, 6500);
      expect(_state(tester).spinIndex, spec.side);
      expect(_state(tester).openClip, CarClip.charge);
      expect(tester.hasRunningAnimations, isTrue); // Enerji akışı.

      await tester.pumpWidget(_stage(model: m));
      await _run(tester, 5500);
      expect(tester.hasRunningAnimations, isFalse);
    });
  }

  testWidgets('son açılan parça öne çıkar, kapanınca öncekine dönülür', (
    tester,
  ) async {
    await tester.pumpWidget(_stage());
    await tester.pumpWidget(_stage(pose: const CarPose(locked: false)));
    await _run(tester, 2000);
    expect(_state(tester).openClip, CarClip.doors);
    await tester.pumpWidget(
      _stage(pose: const CarPose(locked: false, trunkOpen: true)),
    );
    await _run(tester, 5000);
    expect(_state(tester).openClip, CarClip.trunk);
    await tester.pumpWidget(_stage(pose: const CarPose(locked: false)));
    await _run(tester, 5000);
    expect(_state(tester).openClip, CarClip.doors);
  });

  testWidgets('parmakla döner; açık parça varsa sonra ona geri gelir', (
    tester,
  ) async {
    await tester.pumpWidget(_stage(pose: const CarPose(trunkOpen: true)));
    final rear = CarStageSpec.of(CarModel.suv).rear;
    expect(_state(tester).openClip, CarClip.trunk);
    final g = await tester.startGesture(
      tester.getCenter(find.byType(CarStage)),
    );
    await g.moveBy(const Offset(40, 0));
    await _run(tester, 1000);
    await g.moveBy(const Offset(160, 0));
    await _run(tester, 100);
    expect(_state(tester).openClip, isNull);
    expect(_state(tester).spinIndex, isNot(rear));
    await g.up();
    await _run(tester, 10000);
    expect(_state(tester).spinIndex, rear);
    expect(_state(tester).openClip, CarClip.trunk);
  });

  testWidgets('hareketi azalt: duruş anında, animasyonsuz', (tester) async {
    await tester.pumpWidget(_stage(reduce: true));
    await tester.pumpWidget(_stage(reduce: true, charging: true));
    expect(_state(tester).openClip, CarClip.charge);
    await _run(tester, 400);
    expect(tester.hasRunningAnimations, isFalse);
  });
}
