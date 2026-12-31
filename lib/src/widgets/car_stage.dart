/// 360° araç sahnesi.
///
/// Araç, 360° karelerden oynatılır
/// (`assets/car360/{model}/{renk}/`):
///  * `sNN` tam tur (SUV 71 kare / 5°, sedan 24 kare / 15°),
///  * `dNN` kapılar, `tNN` bagaj, `cNN` şarj kapağı + fiş.
///
/// Duruş değişince araç önce ilgili açıya döner, sonra klip oynar: bagajda
/// arkaya, şarjda şarj girişinin olduğu sağ yana, kilitte ön çapraza. Kullanıcı
/// parmağıyla çevirebilir; açık bir klip varsa sahne birkaç saniye sonra ona
/// geri döner. Sistemde "hareketi azalt" açıksa geçişler anında olur.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import '../ui/appearance/car_catalog.dart';
import '../ui/car_pose.dart';

/// Belirli bir açıda oynayan klip.
enum CarClip {
  doors('d', 8, 900),
  trunk('t', 11, 1300),
  charge('c', 8, 2600);

  const CarClip(this.prefix, this.frames, this.openMs);

  final String prefix;
  final int frames;
  final int openMs;
}

/// Kadraj: görselin yatay merkezi ve yakınlık.
typedef CarFraming = ({double cx, double zoom});

/// Modele özgü kare numaraları ve ışık/kablo konumları (kareye göre 0–1).
class CarStageSpec {
  const CarStageSpec({
    required this.spinFrames,
    required this.front,
    required this.rear,
    required this.side,
    required this.frontView,
    required this.rearView,
    required this.port,
    required this.lamps,
    required this.runningLight,
    required this.cable,
  });

  final int spinFrames;
  final int front;
  final int rear;
  final int side;
  final CarFraming frontView;
  final CarFraming rearView;
  final Offset port;
  final List<Offset> lamps;
  final List<Offset> runningLight;
  final List<Offset> cable;

  static const double aspect = 1500 / 880;

  static CarStageSpec of(CarModel m) => switch (m) {
    CarModel.suv => _suv,
    CarModel.sedan => _sedan,
  };

  int frameOf(CarClip? clip) => switch (clip) {
    CarClip.trunk => rear,
    CarClip.charge => side,
    CarClip.doors || null => front,
  };

  CarFraming viewOf(CarClip? clip) => switch (clip) {
    CarClip.trunk => rearView,
    CarClip.charge => (cx: .5, zoom: .99),
    CarClip.doors || null => frontView,
  };
}

const _suv = CarStageSpec(
  spinFrames: 71,
  front: 8,
  rear: 60,
  side: 36,
  frontView: (cx: .465, zoom: 1.10),
  rearView: (cx: .575, zoom: 1.12),
  port: Offset(.738, .516),
  lamps: [Offset(.1808, .6364), Offset(.2284, .6327)],
  runningLight: [
    Offset(.1541, .7273),
    Offset(.1988, .7323),
    Offset(.2392, .8527),
  ],
  cable: [
    Offset(.738, .557), Offset(.742, .622), Offset(.738, .688), //
    Offset(.734, .754), Offset(.738, .820), Offset(.755, .881), //
    Offset(.784, .921), Offset(.821, .934), Offset(.863, .927), //
    Offset(.908, .911), Offset(.952, .893), Offset(1.03, .889),
  ],
);

const _sedan = CarStageSpec(
  spinFrames: 24,
  front: 3,
  rear: 20,
  side: 12,
  frontView: (cx: .445, zoom: 1.14),
  rearView: (cx: .535, zoom: 1.16),
  port: Offset(.6987, .557),
  lamps: [Offset(.2427, .6159), Offset(.2827, .5989)],
  runningLight: [
    Offset(.2053, .6818),
    Offset(.2720, .6864),
    Offset(.2767, .7875),
  ],
  cable: [
    Offset(.699, .596), Offset(.702, .660), Offset(.697, .727), //
    Offset(.695, .792), Offset(.709, .852), Offset(.737, .898), //
    Offset(.772, .918), Offset(.811, .920), Offset(.853, .908), //
    Offset(.895, .891), Offset(.938, .875), Offset(1.02, .876),
  ],
);

/// Tam tur karesi yolu.
String carSpinPath(CarModel m, CarColorSpec c, int i) =>
    'assets/car360/${m.id}/${c.id}/s${'$i'.padLeft(2, '0')}.webp';

/// Klip karesi yolu ([i] 1'den başlar; 0 → klipsiz tur karesi).
String carClipPath(CarModel m, CarColorSpec c, CarClip clip, int i) => i <= 0
    ? carSpinPath(m, c, CarStageSpec.of(m).frameOf(clip))
    : 'assets/car360/${m.id}/${c.id}/${clip.prefix}'
          '${'$i'.padLeft(2, '0')}.webp';

/// Çözülmüş karelerin sınırlı önbelleği (en eski kullanılan atılır).
class CarFrameCache {
  CarFrameCache._();
  static final CarFrameCache instance = CarFrameCache._();

  static const int capacity = 44;

  final LinkedHashMap<String, ui.Image> _images = LinkedHashMap();
  final Map<String, Future<void>> _loading = {};

  /// Hazırsa kare; sahipliği önbellekte kalır (kullanan `clone` alır).
  ui.Image? peek(String path) {
    final img = _images.remove(path);
    if (img != null) _images[path] = img;
    return img;
  }

  Future<void> load(String path) {
    if (_images.containsKey(path)) return SynchronousFuture<void>(null);
    return _loading[path] ??= _decode(path).whenComplete(() {
      _loading.remove(path);
    });
  }

  Future<void> _decode(String path) async {
    try {
      final data = await rootBundle.load(path);
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      final frame = await codec.getNextFrame();
      codec.dispose();
      _images[path] = frame.image;
      while (_images.length > capacity) {
        _images.remove(_images.keys.first)!.dispose();
      }
    } catch (_) {
      // Kare yoksa sahne önceki kareyi göstermeyi sürdürür.
    }
  }

  @visibleForTesting
  void clear() {
    for (final i in _images.values) {
      i.dispose();
    }
    _images.clear();
  }
}

class CarStage extends StatefulWidget {
  const CarStage({
    super.key,
    required this.model,
    required this.color,
    this.pose = const CarPose(),
    this.charging = false,
    this.height,
    this.bleed = 18,
    this.interactive = true,
    this.intro = false,
  });

  final CarModel model;
  final CarColorSpec color;

  /// Kapı, bagaj ve ışık duruşu.
  final CarPose pose;

  /// Şarj görünümü (yandan, kapak açık, fiş takılı).
  final bool charging;

  /// `null` → genişliğe göre tam boy sahne; verilirse bu yüksekliğe sığar.
  final double? height;

  /// Üst öğenin yatay dolgusu kadar dışarı taşma.
  final double bleed;

  /// Parmakla çevirme.
  final bool interactive;

  /// İlk açılışta kısa bir dönüşle sahneye girer.
  final bool intro;

  @override
  State<CarStage> createState() => CarStageState();
}

@visibleForTesting
class CarStageState extends State<CarStage>
    with SingleTickerProviderStateMixin {
  /// Kullanıcı bir kez çevirdiyse ipucu bir daha gösterilmez.
  static bool _hintSeen = false;

  static const Duration _returnAfter = Duration(seconds: 5);

  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;

  late double _spin = _spec.front.toDouble();
  CarClip? _clip;
  double _clipT = 0;
  CarClip? _focus;
  double _light = 0;
  double _flash = 1; // 1 → bitti
  double _flow = 0;
  late double _cx = _spec.frontView.cx;
  late double _zoom = _spec.frontView.zoom;

  bool _userControl = false;
  bool _dragging = false;
  double _fling = 0;
  Timer? _returnTimer;
  bool _reduce = false;
  bool _started = false;

  ui.Image? _frameA;
  ui.Image? _frameB;
  double _mix = 0;
  String? _pathA;
  String? _pathB;

  CarStageSpec get _spec => CarStageSpec.of(widget.model);

  @visibleForTesting
  CarClip? get openClip => _clipT >= 1 ? _clip : null;
  @visibleForTesting
  int get spinIndex => _spin.round() % _spec.spinFrames;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!_started) {
      _started = true;
      _focus = _pickFocus(null);
      _light = widget.pose.started ? 1 : 0;
      if (widget.intro && !_reduce) {
        _spin = _spec.frameOf(_focus) - _spec.spinFrames * .22;
      } else {
        // İlk çizimde duruş hazır gelir; geçiş yalnızca değişimde oynar.
        _jumpToTarget();
      }
    } else if (_reduce) {
      _jumpToTarget();
    }
    _refreshFrames();
    _wake();
  }

  @override
  void didUpdateWidget(CarStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final p = widget.pose, o = oldWidget.pose;
    if (widget.model != oldWidget.model) {
      _spin =
          _spin *
          _spec.spinFrames /
          CarStageSpec.of(oldWidget.model).spinFrames;
      _userControl = false;
    }
    final CarClip? opened;
    if (p.trunkOpen && !o.trunkOpen) {
      opened = CarClip.trunk;
    } else if (p.doorsOpen && !o.doorsOpen) {
      opened = CarClip.doors;
    } else if (widget.charging && !oldWidget.charging) {
      opened = CarClip.charge;
    } else {
      opened = null;
    }
    if (p != o || widget.charging != oldWidget.charging) {
      _focus = _pickFocus(opened);
      _userControl = false;
      _fling = 0;
      _returnTimer?.cancel();
      if (p.locked != o.locked && p.locked != null && !_reduce) _flash = 0;
    }
    if (_reduce) _jumpToTarget();
    _refreshFrames();
    _wake();
  }

  /// Son açılan parça öne çıkar; o kapanınca hâlâ açık olana geçilir.
  CarClip? _pickFocus(CarClip? opened) {
    bool open(CarClip c) => switch (c) {
      CarClip.trunk => widget.pose.trunkOpen,
      CarClip.doors => widget.pose.doorsOpen,
      CarClip.charge => widget.charging,
    };
    if (opened != null) return opened;
    final current = _focus;
    if (current != null && open(current)) return current;
    for (final c in [CarClip.trunk, CarClip.doors, CarClip.charge]) {
      if (open(c)) return c;
    }
    return null;
  }

  void _jumpToTarget() {
    if (_userControl) return;
    _spin = _spec.frameOf(_focus).toDouble();
    _clip = _focus;
    _clipT = _focus == null ? 0 : 1;
    _light = widget.pose.started ? 1 : 0;
    _flash = 1;
    final v = _spec.viewOf(_focus);
    _cx = v.cx;
    _zoom = v.zoom;
  }

  // ---- zaman ---------------------------------------------------------------

  void _wake() {
    if (_ticker.isActive || !_needsTick) return;
    _last = Duration.zero;
    _ticker.start();
  }

  bool get _flowing =>
      widget.charging && _clip == CarClip.charge && _clipT >= 1 && !_reduce;

  bool get _needsTick {
    if (_flowing || _flash < 1 || _fling != 0) return true;
    final wantClip = _userControl ? null : _focus;
    if (_clip != wantClip || (wantClip != null && _clipT < 1)) return true;
    if ((_light - (widget.pose.started ? 1 : 0)).abs() > .001) return true;
    if (!_userControl && _distance(_spec.frameOf(_focus)).abs() > .001) {
      return true;
    }
    final v = _view;
    return (_cx - v.cx).abs() > .0015 || (_zoom - v.zoom).abs() > .002;
  }

  CarFraming get _view =>
      _userControl ? (cx: .5, zoom: 1.0) : _spec.viewOf(_focus);

  /// Hedef kareye en kısa yönlü uzaklık.
  double _distance(int target) {
    final n = _spec.spinFrames;
    var d = (target - _spin) % n;
    if (d > n / 2) d -= n;
    return d;
  }

  void _tick(Duration now) {
    final dt = math.min((now - _last).inMicroseconds / 1e6, .05);
    _last = now;
    if (dt <= 0) return;
    final n = _spec.spinFrames;
    final wantClip = _userControl ? null : _focus;

    if (_clip != null && _clip != wantClip) {
      // Önce açık parça kapanır, sonra araç döner.
      _clipT -= dt / (_clip!.openMs * .00055);
      if (_clipT <= 0) {
        _clipT = 0;
        _clip = null;
      }
    } else if (_userControl) {
      if (!_dragging && _fling != 0) {
        _spin += _fling * dt;
        _fling *= math.exp(-3.2 * dt);
        if (_fling.abs() < n * .02) {
          _fling = 0;
          _spin = _spin.roundToDouble();
        }
      }
    } else {
      final d = _distance(_spec.frameOf(_focus));
      if (d.abs() > .001) {
        final speed = (d.abs() * 4.2).clamp(n * .06, n * .62) * dt;
        _spin = speed >= d.abs()
            ? _spec.frameOf(_focus).toDouble()
            : _spin + speed * d.sign;
      } else if (wantClip != null && _clipT < 1) {
        _clip = wantClip;
        _clipT = math.min(1, _clipT + dt / (wantClip.openMs / 1000));
      }
    }

    final lightTo = widget.pose.started ? 1.0 : 0.0;
    _light += (lightTo - _light).clamp(-dt * 2.4, dt * 2.4);
    if (_flash < 1) _flash = math.min(1, _flash + dt / 1.1);
    if (_flowing) _flow = (_flow + dt / 1.9) % 1;
    final k = 1 - math.exp(-5 * dt);
    _cx += (_view.cx - _cx) * k;
    _zoom += (_view.zoom - _zoom) * k;

    _refreshFrames();
    setState(() {});
    if (!_needsTick) _ticker.stop();
  }

  // ---- kareler -------------------------------------------------------------

  String _path(int i) {
    final n = _spec.spinFrames;
    return carSpinPath(widget.model, widget.color, ((i % n) + n) % n);
  }

  void _refreshFrames() {
    final String a;
    String? b;
    var mix = 0.0;
    final clip = _clip;
    if (clip != null && _clipT > 0) {
      final e = clip == CarClip.charge
          ? _clipT
          : Curves.easeInOutCubic.transform(_clipT);
      final f = e * clip.frames;
      a = carClipPath(widget.model, widget.color, clip, f.floor());
      if (f.floor() < clip.frames) {
        b = carClipPath(widget.model, widget.color, clip, f.floor() + 1);
      }
      // Şarjda fişin belirmesi yumuşak; parça hareketinde net kare.
      mix = clip == CarClip.charge ? f - f.floor() : 0;
    } else {
      final f = _spin.floor();
      a = _path(_spin.round());
      if (_spec.spinFrames < 40 && _spin != f) {
        // Seyrek turda (15°) kareler arasında yumuşak geçiş.
        mix = Curves.easeInOut.transform(_spin - f);
        _apply(_path(f), _path(f + 1), mix);
        _prefetch();
        return;
      }
    }
    _apply(a, b, mix);
    _prefetch();
  }

  void _apply(String a, String? b, double mix) {
    final cache = CarFrameCache.instance;
    final ia = cache.peek(a);
    if (ia == null) {
      _request(a);
    } else if (_pathA != a) {
      _frameA?.dispose();
      _frameA = ia.clone();
      _pathA = a;
    }
    final ib = b == null ? null : cache.peek(b);
    if (b != null && ib == null) _request(b);
    if (_pathB != b || (_frameB == null && ib != null)) {
      _frameB?.dispose();
      _frameB = ib?.clone();
      _pathB = b;
    }
    _mix = _frameB == null || _pathA != a ? 0 : mix;
  }

  void _request(String path) {
    unawaited(
      CarFrameCache.instance.load(path).then((_) {
        if (!mounted) return;
        _refreshFrames();
        setState(() {});
      }),
    );
  }

  /// Yaklaşan kareleri önden çözer.
  void _prefetch() {
    final cache = CarFrameCache.instance;
    void want(String p) {
      if (cache.peek(p) == null) unawaited(cache.load(p));
    }

    if (_dragging || _fling != 0) {
      for (var i = 1; i <= 4; i++) {
        want(_path(_spin.round() + i));
        want(_path(_spin.round() - i));
      }
      return;
    }
    if (_userControl) return;
    final d = _distance(_spec.frameOf(_focus));
    for (var i = 1; i <= math.min(8, d.abs().ceil()); i++) {
      want(_path(_spin.round() + (i * d.sign).toInt()));
    }
    final clip = _focus;
    if (clip != null && _clipT < 1 && d.abs() < 14) {
      for (var i = 1; i <= clip.frames; i++) {
        want(carClipPath(widget.model, widget.color, clip, i));
      }
    }
  }

  // ---- parmakla çevirme ----------------------------------------------------

  void _dragStart(DragStartDetails _) {
    _hintSeen = true;
    _returnTimer?.cancel();
    setState(() {
      _dragging = true;
      _userControl = true;
      _fling = 0;
    });
    _wake();
  }

  void _dragUpdate(DragUpdateDetails d, double width) {
    if (_clip != null) return; // Açık parça kapanana kadar bekle.
    setState(() => _spin -= d.primaryDelta! / width * _spec.spinFrames * .55);
    _refreshFrames();
    _wake();
  }

  void _dragEnd(double velocity, double width) {
    _dragging = false;
    final v = -velocity / width * _spec.spinFrames * .30;
    _fling = v.clamp(-_spec.spinFrames * 1.2, _spec.spinFrames * 1.2);
    if (_fling.abs() < _spec.spinFrames * .05 || _reduce) {
      _fling = 0;
      _spin = _spin.roundToDouble();
    }
    _refreshFrames();
    setState(() {});
    _wake();
    if (_focus != null) {
      _returnTimer = Timer(_returnAfter, () {
        if (!mounted) return;
        setState(() => _userControl = false);
        if (_reduce) _jumpToTarget();
        _refreshFrames();
        _wake();
      });
    }
  }

  @override
  void dispose() {
    _returnTimer?.cancel();
    _ticker.dispose();
    _frameA?.dispose();
    _frameB?.dispose();
    super.dispose();
  }

  // ---- çizim ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final spec = _spec;
    return LayoutBuilder(
      builder: (context, c) {
        var w = c.maxWidth + widget.bleed * 2;
        var h = w / CarStageSpec.aspect;
        final maxH = widget.height;
        if (maxH != null && h > maxH) {
          h = maxH;
          w = h * CarStageSpec.aspect;
        }
        // Şarj kapağı açılırken kamera girişe yaklaşır ve geri çekilir.
        final push = _clip == CarClip.charge && _clipT < 1
            ? math.sin(_clipT * math.pi) * .75
            : 0.0;
        final flash = _flash < 1
            ? math.pow(math.sin(_flash * 2 * math.pi), 2).toDouble()
            : 0.0;
        final atFront = _clip == CarClip.doors
            ? true
            : _clip == null && spinIndex == spec.front;
        final scene = CustomPaint(
          key: const Key('car_stage_canvas'),
          size: Size(w, h),
          painter: _StagePainter(
            a: _frameA,
            b: _frameB,
            mix: _mix,
            cx: _cx,
            zoom: _zoom,
            push: push,
            port: spec.port,
            halo: t.isDark
                ? const Color(0xFF6E8FD8).withValues(alpha: .20)
                : Colors.transparent,
            light: atFront ? math.max(flash, _light) : 0,
            beam: atFront ? _light : 0,
            spec: spec,
            flow: _flowing ? _flow : null,
            charged: widget.charging && _clip == CarClip.charge ? _clipT : 0,
            green: t.green,
          ),
        );
        final showHint =
            widget.interactive && maxH == null && !_hintSeen && _focus == null;
        return SizedBox(
          height: h,
          child: OverflowBox(
            minWidth: w,
            maxWidth: w,
            minHeight: h,
            maxHeight: h,
            child: Semantics(
              image: true,
              label:
                  '${widget.color.name} ${widget.model.displayName}'
                  '${switch (_focus) {
                    CarClip.trunk => ', bagaj açık',
                    CarClip.doors => ', kilit açık',
                    CarClip.charge => ', şarj oluyor',
                    null => '',
                  }}',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onHorizontalDragStart: widget.interactive ? _dragStart : null,
                onHorizontalDragUpdate: widget.interactive
                    ? (d) => _dragUpdate(d, w)
                    : null,
                onHorizontalDragEnd: widget.interactive
                    ? (d) => _dragEnd(d.primaryVelocity ?? 0, w)
                    : null,
                onHorizontalDragCancel: widget.interactive
                    ? () => _dragEnd(0, w)
                    : null,
                child: Stack(
                  alignment: Alignment.bottomCenter,
                  children: [
                    scene,
                    if (showHint)
                      Positioned(
                        right: 24,
                        bottom: 10,
                        child: ExcludeSemantics(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                CupertinoIcons.arrow_left_right,
                                size: 12,
                                color: t.label3,
                              ),
                              const SizedBox(width: 5),
                              Text('360°', style: t.statLabel),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _StagePainter extends CustomPainter {
  const _StagePainter({
    required this.a,
    required this.b,
    required this.mix,
    required this.cx,
    required this.zoom,
    required this.push,
    required this.port,
    required this.halo,
    required this.light,
    required this.beam,
    required this.spec,
    required this.flow,
    required this.charged,
    required this.green,
  });

  final ui.Image? a;
  final ui.Image? b;
  final double mix;
  final double cx;
  final double zoom;
  final double push;
  final Offset port;
  final Color halo;
  final double light;
  final double beam;
  final CarStageSpec spec;
  final double? flow;
  final double charged;
  final Color green;

  @override
  void paint(Canvas canvas, Size size) {
    if (halo.a > 0) {
      // Koyu temada siyah araç da zeminden ayrılsın.
      final c = Offset(size.width / 2, size.height * .52);
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.scale(1, .62);
      canvas.drawCircle(
        Offset.zero,
        size.width * .56,
        Paint()
          ..shader = ui.Gradient.radial(Offset.zero, size.width * .56, [
            halo,
            halo.withValues(alpha: 0),
          ]),
      );
      canvas.restore();
    }
    final img = a;
    if (img == null) return;

    final s = zoom * (1 + push);
    final focus = Offset.lerp(Offset(cx, .56), port, push / .75)!;
    canvas.save();
    if (push > 0) {
      canvas.clipRect(
        Rect.fromLTRB(
          -40,
          -size.height * .25,
          size.width + 40,
          size.height + 8,
        ),
      );
    }
    canvas.translate(size.width / 2, size.height * .56);
    canvas.scale(s);
    canvas.translate(-focus.dx * size.width, -focus.dy * size.height);
    if (charged > 0) _floorGlow(canvas, size);
    _image(canvas, size, img, 1);
    if (b != null && mix > 0) _image(canvas, size, b!, mix);
    if (light > 0) _lights(canvas, size);
    if (flow != null) _energy(canvas, size, flow!);
    canvas.restore();
  }

  void _image(Canvas canvas, Size size, ui.Image i, double opacity) =>
      canvas.drawImageRect(
        i,
        Offset.zero & Size(i.width.toDouble(), i.height.toDouble()),
        Offset.zero & size,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Colors.black.withValues(alpha: opacity),
      );

  Offset _at(Offset p, Size s) => Offset(p.dx * s.width, p.dy * s.height);

  void _floorGlow(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width * .5, size.height * .86);
    canvas.scale(1, .13);
    final r = size.width * .5;
    canvas.drawCircle(
      Offset.zero,
      r,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset.zero,
          r,
          [
            green.withValues(alpha: .34 * charged),
            green.withValues(alpha: .14 * charged),
            green.withValues(alpha: 0),
          ],
          const [0, .6, 1],
        ),
    );
    canvas.restore();
  }

  void _lights(Canvas canvas, Size size) {
    const white = Color(0xFFE8F2FF);
    if (beam > 0) {
      canvas.save();
      canvas.translate(size.width * .12, size.height * .94);
      canvas.scale(1, .16);
      final r = size.width * .24;
      canvas.drawCircle(
        Offset.zero,
        r,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(Offset.zero, r, [
            white.withValues(alpha: .26 * beam),
            white.withValues(alpha: 0),
          ]),
      );
      canvas.restore();
    }
    for (final l in spec.lamps) {
      final p = _at(l, size);
      for (final (r, o) in [
        (size.width * .05, .55),
        (size.width * .014, 1.0),
      ]) {
        canvas.drawCircle(
          p,
          r,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.radial(p, r, [
              white.withValues(alpha: o * light),
              white.withValues(alpha: 0),
            ]),
        );
      }
    }
    final line = Path()
      ..addPolygon([for (final p in spec.runningLight) _at(p, size)], false);
    final u = size.width / 400;
    for (final (w, blur, o) in [(8.0, 4.0, .7), (2.0, .4, 1.0)]) {
      canvas.drawPath(
        line,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = w * u
          ..blendMode = BlendMode.plus
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur * u)
          ..color = white.withValues(alpha: o * light),
      );
    }
  }

  /// Kablo boyunca araca akan enerji.
  void _energy(Canvas canvas, Size size, double t) {
    final pts = [for (final p in spec.cable.reversed) _at(p, size)];
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length - 1; i++) {
      final m = (pts[i] + pts[i + 1]) / 2;
      path.quadraticBezierTo(pts[i].dx, pts[i].dy, m.dx, m.dy);
    }
    path.lineTo(pts.last.dx, pts.last.dy);
    final metric = path.computeMetrics().first;
    final u = size.width / 400;
    for (var i = 0; i < 3; i++) {
      final head = metric.length * ((t + i / 3) % 1);
      final seg = metric.extractPath(math.max(0, head - 26 * u), head);
      for (final (w, blur, o) in [(7.0, 3.5, .55), (2.2, .3, 1.0)]) {
        canvas.drawPath(
          seg,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = w * u
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur * u)
            ..color = green.withValues(alpha: o),
        );
      }
    }
    final p = _at(port, size);
    final pulse = .5 + .5 * math.sin(t * 2 * math.pi);
    canvas.drawCircle(
      p,
      13 * u,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(p, 13 * u, [
          green.withValues(alpha: .25 + .35 * pulse),
          green.withValues(alpha: 0),
        ]),
    );
  }

  @override
  bool shouldRepaint(_StagePainter o) =>
      o.a != a ||
      o.b != b ||
      o.mix != mix ||
      o.cx != cx ||
      o.zoom != zoom ||
      o.push != push ||
      o.light != light ||
      o.beam != beam ||
      o.flow != flow ||
      o.charged != charged ||
      o.halo != halo ||
      o.spec != spec;
}
