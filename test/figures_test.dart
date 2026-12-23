import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/domain/exercise_library.dart';
import 'package:ojastrack/domain/exercise_motion.dart';
import 'package:ojastrack/features/figures/figure_painter.dart';
import 'package:ojastrack/features/figures/figure_rig.dart';

const _style = FigureStyle(
  body: Color(0xFF1B2A4A),
  highlight: Color(0xFFFF7A59),
  surface: Color(0xFFF2F5FA),
  shadow: Color(0xFF1B2A4A),
  metal: Color(0xFF6B7890),
  iron: Color(0xFF55607A),
  pad: Color(0xFF9AA6BC),
  frame: Color(0xFF8C98AE),
  mat: Color(0xFFB9A6E8),
  water: Color(0xFF4FC3F7),
);

/// Where each planted limb of [p] should end up, solved. A figure in the
/// air (hips above standing height) reaches its feet toward the floor
/// without touching it, so its legs are left out.
Iterable<(String, V3, V3)> _planted(FigureRig rig, Pose p) sync* {
  final airborne = p.at.y > Bones.standY + 1;
  final body = rig.solve(p, 0);
  V3 anchor(Limb l) => switch (l.on) {
        Anchor.chest => body.neck + body.chest.apply(l.at!),
        Anchor.hips => body.pelvis + body.hips.apply(l.at!),
        _ => l.at!,
      };
  for (final (name, limb, solved) in [
    ('left arm', p.leftArm, body.armL),
    ('right arm', p.rightArm, body.armR),
    ('left leg', p.leftLeg, body.legL),
    ('right leg', p.rightLeg, body.legR),
  ]) {
    if (!limb.reaches || (airborne && name.endsWith('leg'))) continue;
    final reached = name.endsWith('arm') && !limb.flat ? solved.tip : solved.end;
    yield (name, anchor(limb), reached);
  }
}

void main() {
  final names = [for (final e in exerciseLibrary) e.name];
  final diag = Platform.environment.containsKey('OJAS_DIAG');

  test('every library exercise has a motion', () {
    for (final name in names) {
      expect(motionNamed(name), isNotNull, reason: name);
      expect(identical(motionFor(name), motionNamed(name)), isTrue, reason: name);
    }
    expect(motionFor('Something nobody does'), same(genericMotion));
  });

  test('motions have two to four keys and sensible timing', () {
    for (final name in names) {
      final m = motionNamed(name)!;
      expect(m.keys.length, inInclusiveRange(2, 4), reason: name);
      expect(m.duration, inInclusiveRange(0.4, 8.0), reason: name);
      // A loop's still may fall between its last key and its first.
      expect(m.still, m.loop ? inExclusiveRange(-0.001, m.keys.length) : inInclusiveRange(0, m.keys.length - 1),
          reason: name);
    }
  });

  test('key poses keep every joint within its limits', () {
    final problems = <String>[];
    for (final name in names) {
      final rig = FigureRig(motionNamed(name)!);
      for (var k = 0; k < rig.motion.keys.length; k++) {
        final key = rig.motion.keys[k];
        for (final p in [...JointLimits.check(rig.solve(key, 0)), ...JointLimits.checkPose(key)]) {
          problems.add('$name key $k $p');
        }
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('joints stay near their limits all through each motion', () {
    final problems = <String>[];
    for (final name in names) {
      final m = motionNamed(name)!;
      final rig = FigureRig(m);
      for (var i = 0; i < 48; i++) {
        final t = m.duration * i / 48;
        for (final p in JointLimits.check(rig.at(t), slack: 8)) {
          problems.add('$name at ${t.toStringAsFixed(2)} s $p');
        }
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('planted hands and feet reach their marks', () {
    final problems = <String>[];
    for (final name in names) {
      final m = motionNamed(name)!;
      final rig = FigureRig(m);
      for (var k = 0; k < m.keys.length; k++) {
        for (final (limb, want, got) in _planted(rig, m.keys[k])) {
          final miss = (want - got).length;
          if (diag && miss > 0.05) stdout.writeln('$name key $k $limb misses by ${miss.toStringAsFixed(2)}');
          if (miss > 0.6) problems.add('$name key $k $limb misses by ${miss.toStringAsFixed(2)}');
        }
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('feet stay on or above the floor all through each motion', () {
    final problems = <String>[];
    for (final name in names) {
      final m = motionNamed(name)!;
      final rig = FigureRig(m);
      var low = double.infinity;
      var where = '';
      for (var i = 0; i < 40; i++) {
        final t = m.duration * i / 40;
        final body = rig.at(t);
        for (final (side, leg) in [('left', body.legL), ('right', body.legR)]) {
          final y = math.min(leg.heel.y - Bones.heel, leg.tip.y - Bones.toe);
          if (y < low) {
            low = y;
            where = '$side ${leg.heel.y - Bones.heel < leg.tip.y - Bones.toe ? 'heel' : 'toe'} at ${t.toStringAsFixed(2)} s';
          }
        }
      }
      if (diag) stdout.writeln('$name lowest foot ${low.toStringAsFixed(2)} ($where)');
      if (low < -0.3) problems.add('$name foot goes ${(-low).toStringAsFixed(1)} below the floor');
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('every figure paints at many moments without errors', () {
    for (final name in [...names, 'Something nobody does']) {
      final m = motionFor(name);
      final rig = rigFor(m);
      for (var i = 0; i <= 12; i++) {
        final t = m.duration * i / 12;
        expect(rig.at(t).isFinite, isTrue, reason: '$name at $t');
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        paintFigure(canvas, const Rect.fromLTWH(0, 0, 120, 120), rig, t, _style);
        recorder.endRecording().dispose();
      }
      final bounds = motionBounds(rig);
      expect(bounds.width.isFinite && bounds.width > 10, isTrue, reason: name);
      expect(bounds.height.isFinite && bounds.height > 10, isTrue, reason: name);
    }
  });

  test('figures cast a ground shadow, except in water', () async {
    // Everything blue or grey but the shadow, which is red.
    const style = FigureStyle(
      body: Color(0xFF1B2A4A),
      highlight: Color(0xFF2E7D32),
      surface: Color(0xFFFFFFFF),
      shadow: Color(0xFFFF0000),
      metal: Color(0xFF6B7890),
      iron: Color(0xFF55607A),
      pad: Color(0xFF9AA6BC),
      frame: Color(0xFF8C98AE),
      mat: Color(0xFF8C98AE),
      water: Color(0xFF4FC3F7),
    );
    Future<int> shadowPixels(String name) async {
      final rig = rigFor(motionNamed(name)!);
      const side = 200;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)..drawColor(const Color(0xFFFFFFFF), BlendMode.src);
      paintFigure(canvas, const Rect.fromLTWH(0, 0, 200, 200), rig, rig.motion.stillTime, style);
      final image = await recorder.endRecording().toImage(side, side);
      final bytes = (await image.toByteData())!;
      image.dispose();
      var reddish = 0;
      for (var i = 0; i < bytes.lengthInBytes; i += 4) {
        final r = bytes.getUint8(i), g = bytes.getUint8(i + 1), b = bytes.getUint8(i + 2);
        if (r - (g + b) / 2 > 20) reddish++;
      }
      return reddish;
    }

    // Standing, lying on a bench, and hanging clear of the floor.
    for (final name in ['Back squat', 'Bench press', 'Pull-ups']) {
      expect(await shadowPixels(name), greaterThan(10), reason: name);
    }
    expect(await shadowPixels('Swimming'), 0);
  });
}
