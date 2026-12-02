import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

void main() => runApp(const PdfYaziciApp());

// Ekranda sayfa bu cozunurlukte (dpi) cizilir.
const double _viewDpi = 150;
// DejaVu yazi tipinin dogal satir yuksekligi (yazi boyutu carpani).
const double _natural = 1.164;
// Beyaz kutunun yazidan tasma payi (punto).
const double _pad = 1.5;

String _fontName(bool serif) => serif ? 'DejaVuSerif' : 'DejaVuSans';

Color _boxColor(int m) =>
    m == 1 ? const Color(0xFFF4EBD6) : const Color(0xFFFFFFFF);

PdfColor _pdfBox(int m) =>
    m == 1 ? PdfColor.fromInt(0xFFF4EBD6) : PdfColors.white;

/// Bir yazi paragrafi: sayfada bir noktadan baslar, sag sinira kadar
/// otomatik satir atlar. Olculer "punto" (PDF birimi) cinsindendir.
class Para {
  Para({
    required this.page,
    required this.x,
    required this.y,
    required this.x2,
    required this.fs,
    required this.lh,
    required this.serif,
    required this.box,
    this.text = '',
  });

  int page;
  double x;
  double y;
  double x2;
  double fs;
  double lh;
  bool serif;
  int box; // 0 beyaz, 1 krem, 2 kutu yok
  String text;

  Map<String, dynamic> toJson() => {
        'page': page,
        'x': x,
        'y': y,
        'x2': x2,
        'fs': fs,
        'lh': lh,
        'serif': serif,
        'box': box,
        'text': text,
      };

  factory Para.fromJson(Map<String, dynamic> j) => Para(
        page: (j['page'] as num).toInt(),
        x: (j['x'] as num).toDouble(),
        y: (j['y'] as num).toDouble(),
        x2: (j['x2'] as num).toDouble(),
        fs: (j['fs'] as num).toDouble(),
        lh: (j['lh'] as num).toDouble(),
        serif: j['serif'] as bool,
        box: (j['box'] as num).toInt(),
        text: (j['text'] as String?) ?? '',
      );
}

final Map<String, double> _wcache = {};

double measure(String s, bool serif, double fs) {
  if (s.isEmpty) return 0;
  final k = '${serif ? 1 : 0}|$fs|$s';
  final c = _wcache[k];
  if (c != null) return c;
  if (_wcache.length > 30000) _wcache.clear();
  final tp = TextPainter(
    text: TextSpan(
      text: s,
      style: TextStyle(fontFamily: _fontName(serif), fontSize: fs),
    ),
    textDirection: TextDirection.ltr,
    textScaler: TextScaler.noScaling,
  )..layout();
  final w = tp.width;
  tp.dispose();
  _wcache[k] = w;
  return w;
}

/// Paragrafi sag sinira gore satirlara boler (hem ekran hem PDF ayni bolmeyi kullanir).
List<String> wrapPara(Para p) {
  final maxW = math.max(10.0, p.x2 - p.x);
  final sp = measure(' ', p.serif, p.fs);
  final out = <String>[];
  for (final hard in p.text.split('\n')) {
    var line = '';
    var lw = 0.0;
    var first = true;
    for (final w in hard.split(' ')) {
      final ww = measure(w, p.serif, p.fs);
      if (ww > maxW) {
        // Tek basina satira sigmayan cok uzun kelime: harf harf bol.
        if (line.isNotEmpty) out.add(line);
        line = '';
        lw = 0;
        for (final rune in w.runes) {
          final ch = String.fromCharCode(rune);
          final cw = measure(ch, p.serif, p.fs);
          if (lw + cw > maxW && line.isNotEmpty) {
            out.add(line);
            line = '';
            lw = 0;
          }
          line += ch;
          lw += cw;
        }
        first = false;
        continue;
      }
      final add = first ? ww : sp + ww;
      if (!first && lw + add > maxW) {
        out.add(line);
        line = w;
        lw = ww;
      } else {
        line = first ? w : '$line $w';
        lw += add;
      }
      first = false;
    }
    out.add(line);
  }
  return out;
}

/// Ayri bir is parcaciginda calisir: PNG -> JPEG (dosya kucuk kalsin diye).
Uint8List _toJpg(List<Object> a) {
  final png = a[0] as Uint8List;
  final q = a[1] as int;
  final dec = img.decodePng(png);
  if (dec == null) throw Exception('Resim cozulemedi');
  var needFlatten = false;
  if (dec.numChannels == 4) {
    final stepX = math.max(1, dec.width ~/ 20);
    final stepY = math.max(1, dec.height ~/ 20);
    for (var yy = 0; yy < dec.height && !needFlatten; yy += stepY) {
      for (var xx = 0; xx < dec.width; xx += stepX) {
        if (dec.getPixel(xx, yy).a < 250) {
          needFlatten = true;
          break;
        }
      }
    }
  }
  if (!needFlatten) {
    return Uint8List.fromList(img.encodeJpg(dec, quality: q));
  }
  final bg = img.Image(width: dec.width, height: dec.height, numChannels: 3);
  img.fill(bg, color: img.ColorRgb8(255, 255, 255));
  img.compositeImage(bg, dec);
  return Uint8List.fromList(img.encodeJpg(bg, quality: q));
}

class _Pg {
  _Pg(this.png, this.w, this.h);
  final Uint8List png;
  final double w; // punto
  final double h;
}

class PdfYaziciApp extends StatelessWidget {
  const PdfYaziciApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PDF Yazıcı',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  Uint8List? _bytes;
  String? _name;
  String? _key;
  int _count = 0;
  bool _countKnown = true;
  int _page = 0;
  _Pg? _cur;
  final Map<int, _Pg> _cache = {};
  int _tok = 0;
  Future<void> _chain = Future<void>.value();

  final List<Para> paras = [];
  Para? _active;

  double _fs = 12;
  double _lh = 1.35;
  double _x2f = 0.92;
  bool _serif = true;
  int _box = 0;

  final TextEditingController _ctl = TextEditingController();
  final FocusNode _focus = FocusNode();
  final TransformationController _tc = TransformationController();
  double _vw = 0;
  double _vh = 0;
  Timer? _saveTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _saveTimer?.cancel();
    _ctl.dispose();
    _focus.dispose();
    _tc.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _saveTimer?.cancel();
      _saveWork();
    }
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));
  }

  // ---------------------------------------------------------------- kayit

  Future<File?> _workFile() async {
    if (_key == null) return null;
    final d = await getApplicationDocumentsDirectory();
    return File('${d.path}/is_$_key.json');
  }

  void _dirty() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 1), _saveWork);
  }

  Future<void> _saveWork() async {
    try {
      final f = await _workFile();
      if (f == null) return;
      final data = {
        'page': _page,
        'def': {
          'fs': _fs,
          'lh': _lh,
          'x2f': _x2f,
          'serif': _serif,
          'box': _box,
        },
        'paras':
            paras.where((p) => p.text.isNotEmpty).map((p) => p.toJson()).toList(),
      };
      await f.writeAsString(jsonEncode(data));
    } catch (_) {}
  }

  Future<void> _loadWork() async {
    try {
      final f = await _workFile();
      if (f == null || !await f.exists()) return;
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final list = (j['paras'] as List)
          .map((e) => Para.fromJson(e as Map<String, dynamic>))
          .toList();
      paras
        ..clear()
        ..addAll(list);
      final pg = ((j['page'] as num?) ?? 0).toInt();
      _page = pg.clamp(0, _count - 1).toInt();
      final d = j['def'] as Map<String, dynamic>?;
      if (d != null) {
        _fs = (d['fs'] as num).toDouble();
        _lh = (d['lh'] as num).toDouble();
        _x2f = (d['x2f'] as num).toDouble();
        _serif = d['serif'] as bool;
        _box = (d['box'] as num).toInt();
      }
      if (list.isNotEmpty) {
        _toast('Önceki çalışman yüklendi (${list.length} paragraf)');
      }
    } catch (_) {}
  }

  // ----------------------------------------------------------- sayfa okuma

  Future<T> _serial<T>(Future<T> Function() f) {
    final c = Completer<T>();
    _chain = _chain.then((_) async {
      try {
        c.complete(await f());
      } catch (e, st) {
        c.completeError(e, st);
      }
    });
    return c.future;
  }

  Future<_Pg> _getPage(int i) async {
    final hit = _cache[i];
    if (hit != null) return hit;
    final pg = await _serial<_Pg>(() async {
      final again = _cache[i];
      if (again != null) return again;
      final bytes = _bytes!;
      PdfRaster? r;
      await for (final x in Printing.raster(bytes, pages: [i], dpi: _viewDpi)) {
        r = x;
        break;
      }
      if (r == null) throw Exception('Sayfa okunamadı');
      final png = await r.toPng();
      return _Pg(png, r.width * 72 / _viewDpi, r.height * 72 / _viewDpi);
    });
    _cache[i] = pg;
    while (_cache.length > 5) {
      final far = _cache.keys
          .reduce((a, b) => (a - _page).abs() > (b - _page).abs() ? a : b);
      _cache.remove(far);
    }
    return pg;
  }

  Future<void> _show(int i) async {
    final token = ++_tok;
    try {
      final pg = await _getPage(i);
      if (!mounted || token != _tok) return;
      setState(() => _cur = pg);
      _tc.value = Matrix4.identity();
      if (i + 1 < _count) {
        _getPage(i + 1).then((_) {}, onError: (Object _) {});
      }
    } catch (e) {
      if (mounted && token == _tok) _toast('Sayfa açılamadı: $e');
    }
  }

  void _finish() {
    _active = null;
    _ctl.clear();
    _focus.unfocus();
    paras.removeWhere((p) => p.text.isEmpty);
  }

  void _go(int i) {
    if (i < 0 || i >= _count) return;
    _finish();
    setState(() {
      _page = i;
      _cur = null;
    });
    _show(i);
    _dirty();
  }

  Future<T> _withBusy<T>(String msg, Future<T> Function() f) async {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              const CircularProgressIndicator(),
              const SizedBox(width: 16),
              Expanded(child: Text(msg)),
            ],
          ),
        ),
      ),
    );
    try {
      return await f();
    } finally {
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
    }
  }

  /// PDF dosyasinin icinden sayfa sayisini okur (sayfalari cizmeden, aninda).
  int _guessCount(Uint8List b) {
    final s = latin1.decode(b, allowInvalid: true);
    var best = 0;
    for (final m
        in RegExp(r'<<[^<>]*?/Type\s*/Pages\b[^<>]*?>>').allMatches(s)) {
      final t = m.group(0)!;
      if (t.contains('/Parent')) continue;
      final c = RegExp(r'/Count\s+(\d+)').firstMatch(t);
      if (c != null) best = math.max(best, int.parse(c.group(1)!));
    }
    return best;
  }

  /// Sayi dosyadan okunamazsa: arkada sayfalari sayar, sen beklemeden okursun.
  Future<void> _countInBackground(Uint8List b) async {
    var n = 0;
    try {
      await for (final _ in Printing.raster(b, dpi: 6)) {
        if (!identical(_bytes, b) || !mounted) return;
        n++;
        if (n % 5 == 0 || n == 1) setState(() => _count = math.max(_count, n));
      }
    } catch (_) {}
    if (!identical(_bytes, b) || !mounted) return;
    setState(() {
      _count = math.max(1, n);
      _countKnown = true;
    });
  }

  Future<void> _open() async {
    final r = await FilePicker.platform
        .pickFiles(type: FileType.custom, allowedExtensions: ['pdf']);
    if (r == null || r.files.isEmpty || r.files.first.path == null) return;
    final f = r.files.first;
    try {
      final b = await _withBusy<Uint8List>(
        'PDF okunuyor...',
        () => File(f.path!).readAsBytes(),
      );
      final guess = _guessCount(b);
      _finish();
      paras.clear();
      _cache.clear();
      _bytes = b;
      _name = f.name;
      _count = guess > 0 ? guess : 1;
      _countKnown = guess > 0;
      _page = 0;
      _cur = null;
      _key =
          '${f.name.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_')}_${b.length}';
      await _loadWork();
      if (!mounted) return;
      setState(() {});
      _show(_page);
      if (!_countKnown) _countInBackground(b);
    } catch (e) {
      _toast('PDF açılamadı: $e');
    }
  }

  // ------------------------------------------------------------ yazma

  Para _mk(double x, double y) {
    final w = _cur!.w;
    final x2 = math.min(w, math.max(_x2f * w, x + 60));
    return Para(
      page: _page,
      x: x,
      y: y,
      x2: x2,
      fs: _fs,
      lh: _lh,
      serif: _serif,
      box: _box,
    );
  }

  void _activate(Para p) {
    _active = p;
    _ctl.text = p.text;
    _ctl.selection = TextSelection.collapsed(offset: p.text.length);
    _fs = p.fs;
    _lh = p.lh;
    _serif = p.serif;
    _box = p.box;
    setState(() {});
    _focus.requestFocus();
    _later(_follow);
  }

  void _later(VoidCallback f) {
    Future<void>.delayed(const Duration(milliseconds: 350), () {
      if (mounted) f();
    });
  }

  void _onTap(Offset lp, double s) {
    if (_cur == null) return;
    final x = lp.dx / s;
    final y = lp.dy / s;
    for (final p in paras.reversed) {
      if (p.page != _page || p.text.isEmpty) continue;
      final n = wrapPara(p).length;
      final r = Rect.fromLTRB(p.x - 4, p.y, p.x2, p.y + n * p.fs * p.lh);
      if (r.contains(Offset(x, y))) {
        _activate(p);
        return;
      }
    }
    final lh = _fs * _lh;
    final py = math.max(0.0, y - lh / 2);
    final a = _active;
    if (a != null && a.page == _page && a.text.trim().isEmpty) {
      a.x = x;
      a.y = py;
      a.x2 = math.min(_cur!.w, math.max(_x2f * _cur!.w, x + 60));
      setState(() {});
    } else {
      final np = _mk(x, py);
      paras.add(np);
      _active = np;
      _ctl.clear();
      setState(() {});
    }
    _focus.requestFocus();
    _later(_follow);
  }

  void _onText(String t) {
    final a = _active;
    if (a == null) return;
    a.text = t;
    setState(() {});
    _follow();
    _dirty();
  }

  void _nextPara() {
    final a = _active;
    if (a == null || _cur == null || a.text.trim().isEmpty) return;
    final n = wrapPara(a).length;
    final ny = math.min(_cur!.h - 10, a.y + n * a.fs * a.lh);
    final np = _mk(a.x, ny);
    paras.add(np);
    _active = np;
    _ctl.clear();
    setState(() {});
    _focus.requestFocus();
    _later(_follow);
  }

  void _deleteActive() {
    final a = _active;
    if (a == null) return;
    paras.remove(a);
    _active = null;
    _ctl.clear();
    setState(() {});
    _dirty();
  }

  void _nudge(double dx, double dy) {
    final a = _active;
    if (a == null) return;
    a.x += dx;
    a.x2 += dx;
    a.y += dy;
    _dirty();
  }

  /// Yazilan satir ekranin disina cikarsa sayfayi kaydirip gorunur tutar.
  void _follow() {
    final p = _active;
    final pg = _cur;
    if (p == null || pg == null || _vw == 0 || _vh == 0) return;
    final s = _vw / pg.w;
    final n = wrapPara(p).length;
    final bottom = (p.y + n * p.fs * p.lh) * s;
    final sc = _tc.value.getMaxScaleOnAxis();
    final m = _tc.value.clone();
    final t = m.getTranslation();
    final vis = bottom * sc + t.y;
    if (vis > _vh * 0.15 && vis < _vh * 0.85) return;
    var ty = _vh * 0.45 - bottom * sc;
    final minTy = _vh - pg.h * s * sc;
    ty = ty.clamp(math.min(minTy, 0.0), 0.0).toDouble();
    m.setTranslationRaw(t.x, ty, 0);
    _tc.value = m;
  }

  // ------------------------------------------------------------ PDF kaydet

  pw.Page _pdfPage(double w, double h, Uint8List jpg, List<Para> ps,
      pw.Font sans, pw.Font serif) {
    final pic = pw.MemoryImage(jpg);
    final boxes = <pw.Widget>[];
    final texts = <pw.Widget>[];
    for (final p in ps) {
      final lines = wrapPara(p);
      final lh = p.fs * p.lh;
      final font = p.serif ? serif : sans;
      for (var i = 0; i < lines.length; i++) {
        final ln = lines[i];
        if (ln.trim().isEmpty) continue;
        final top = p.y + i * lh;
        if (p.box != 2) {
          final bw = measure(ln, p.serif, p.fs) + 2 * _pad;
          boxes.add(pw.Positioned(
            left: p.x - _pad,
            top: top,
            child: pw.Container(width: bw, height: lh, color: _pdfBox(p.box)),
          ));
        }
        texts.add(pw.Positioned(
          left: p.x,
          top: top + (lh - _natural * p.fs) / 2,
          child: pw.Text(
            ln,
            softWrap: false,
            style: pw.TextStyle(
                font: font, fontSize: p.fs, color: PdfColors.black),
          ),
        ));
      }
    }
    return pw.Page(
      pageFormat: PdfPageFormat(w, h),
      margin: pw.EdgeInsets.zero,
      build: (pw.Context ctx) => pw.Stack(
        children: [
          pw.Positioned(
            left: 0,
            top: 0,
            child: pw.Image(pic, width: w, height: h, fit: pw.BoxFit.fill),
          ),
          ...boxes,
          ...texts,
        ],
      ),
    );
  }

  Future<void> _saveDialog() async {
    if (_bytes == null) return;
    if (!_countKnown) {
      _toast('Sayfalar arkada sayılıyor, bitince kaydedebilirsin');
      return;
    }
    var only = false;
    var dpi = 150;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('PDF olarak kaydet'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Hangi sayfalar?'),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Tüm kitap'),
                    selected: !only,
                    onSelected: (_) => setS(() => only = false),
                  ),
                  ChoiceChip(
                    label: const Text('Sadece yazdıklarım'),
                    selected: only,
                    onSelected: (_) => setS(() => only = true),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Text('Resim kalitesi'),
              Wrap(
                spacing: 8,
                children: [
                  for (final e in {110: 'Küçük dosya', 150: 'Orta', 200: 'Yüksek'}
                      .entries)
                    ChoiceChip(
                      label: Text(e.value),
                      selected: dpi == e.key,
                      onSelected: (_) => setS(() => dpi = e.key),
                    ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Vazgeç')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Kaydet')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await _export(only, dpi);
  }

  Future<void> _export(bool only, int dpi) async {
    _finish();
    setState(() {});
    final byPage = <int, List<Para>>{};
    for (final p in paras) {
      if (p.text.trim().isEmpty) continue;
      byPage.putIfAbsent(p.page, () => []).add(p);
    }
    final List<int> pages;
    if (only) {
      pages = byPage.keys.toList()..sort();
    } else {
      pages = List<int>.generate(_count, (i) => i);
    }
    if (pages.isEmpty) {
      _toast('Henüz hiç yazı yazılmamış');
      return;
    }
    final prog = ValueNotifier<int>(0);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Text('PDF hazırlanıyor...'),
          content: ValueListenableBuilder<int>(
            valueListenable: prog,
            builder: (_, v, __) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LinearProgressIndicator(value: v / pages.length),
                const SizedBox(height: 12),
                Text('$v / ${pages.length} sayfa'),
              ],
            ),
          ),
        ),
      ),
    );
    Uint8List? out;
    String? err;
    try {
      final sans =
          pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans.ttf'));
      final serif =
          pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSerif.ttf'));
      final doc = pw.Document();
      for (var i = 0; i < pages.length; i += 3) {
        final chunk = pages.sublist(i, math.min(i + 3, pages.length));
        var k = 0;
        await for (final r
            in Printing.raster(_bytes!, pages: chunk, dpi: dpi.toDouble())) {
          final pageNo = chunk[k++];
          final png = await r.toPng();
          final jpg = await compute(_toJpg, <Object>[png, 80]);
          doc.addPage(_pdfPage(
            r.width * 72 / dpi,
            r.height * 72 / dpi,
            jpg,
            byPage[pageNo] ?? const <Para>[],
            sans,
            serif,
          ));
          prog.value++;
        }
      }
      out = await doc.save();
    } catch (e) {
      err = e.toString();
    }
    if (mounted) Navigator.of(context, rootNavigator: true).pop();
    if (out == null) {
      _toast('PDF hazırlanamadı: $err');
      return;
    }
    final base =
        (_name ?? 'kitap').replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
    try {
      final path = await FilePicker.platform.saveFile(
        dialogTitle: 'PDF kaydet',
        fileName: '${base}_yazili.pdf',
        bytes: out,
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      _toast(path == null
          ? 'Kaydetme ekranı kapandı (iptal edilmiş olabilir)'
          : 'Kaydedildi');
    } catch (e) {
      _toast('Kaydedilemedi: $e');
    }
  }

  // ------------------------------------------------------------ arayuz

  Future<void> _gotoDialog() async {
    final c = TextEditingController(text: '${_page + 1}');
    final v = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sayfaya git'),
        content: TextField(
          controller: c,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: InputDecoration(hintText: '1 - $_count'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Vazgeç')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, int.tryParse(c.text)),
              child: const Text('Git')),
        ],
      ),
    );
    if (v != null) _go((v - 1).clamp(0, _count - 1).toInt());
  }

  Widget _row(String label, double value, double min, double max, int div,
      String txt, ValueChanged<double> onChanged) {
    return Row(
      children: [
        SizedBox(width: 105, child: Text(label)),
        Expanded(
          child: Slider(
            value: value.clamp(min, max).toDouble(),
            min: min,
            max: max,
            divisions: div,
            onChanged: onChanged,
          ),
        ),
        SizedBox(width: 44, child: Text(txt, textAlign: TextAlign.end)),
      ],
    );
  }

  void _settings() {
    showModalBottomSheet<void>(
      context: context,
      barrierColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
        void upd(VoidCallback f) {
          setState(f);
          setS(() {});
        }

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_active == null)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 4),
                    child: Text(
                      'Not: Önce sayfaya dokunup yazıya başla. Burdaki ayarlar yazdığın paragrafa uygulanır.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                _row('Yazı boyutu', _fs, 5, 40, 70, _fs.toStringAsFixed(1),
                    (v) => upd(() {
                          _fs = v;
                          _active?.fs = v;
                          _dirty();
                        })),
                _row('Satır aralığı', _lh, 1.0, 2.5, 30, _lh.toStringAsFixed(2),
                    (v) => upd(() {
                          _lh = v;
                          _active?.lh = v;
                          _dirty();
                        })),
                _row('Sağ sınır', _x2f, 0.3, 1.0, 70,
                    '%${(_x2f * 100).round()}', (v) {
                  upd(() {
                    _x2f = v;
                    final w = _cur?.w;
                    final a = _active;
                    if (a != null && w != null) {
                      a.x2 = math.max(a.x + 30, v * w);
                    }
                    _dirty();
                  });
                }),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text('Yazı tipi:'),
                    ChoiceChip(
                      label: const Text('Kitap (serif)'),
                      selected: _serif,
                      onSelected: (_) => upd(() {
                        _serif = true;
                        _active?.serif = true;
                        _dirty();
                      }),
                    ),
                    ChoiceChip(
                      label: const Text('Düz (sans)'),
                      selected: !_serif,
                      onSelected: (_) => upd(() {
                        _serif = false;
                        _active?.serif = false;
                        _dirty();
                      }),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text('Kutu:'),
                    for (final e in {0: 'Beyaz', 1: 'Krem', 2: 'Yok'}.entries)
                      ChoiceChip(
                        label: Text(e.value),
                        selected: _box == e.key,
                        onSelected: (_) => upd(() {
                          _box = e.key;
                          _active?.box = e.key;
                          _dirty();
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text('Konum (basılı tut):  '),
                    _Hold(
                        icon: Icons.arrow_back,
                        onStep: () => upd(() => _nudge(-1, 0))),
                    _Hold(
                        icon: Icons.arrow_upward,
                        onStep: () => upd(() => _nudge(0, -1))),
                    _Hold(
                        icon: Icons.arrow_downward,
                        onStep: () => upd(() => _nudge(0, 1))),
                    _Hold(
                        icon: Icons.arrow_forward,
                        onStep: () => upd(() => _nudge(1, 0))),
                  ],
                ),
              ],
            ),
          ),
        );
      }),
    );
  }

  Widget _welcome() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.edit_document, size: 72),
            const SizedBox(height: 16),
            const Text(
              'Resimli (taranmış) PDF kitabın sayfasında yazının üstüne beyaz kutu koyup kendi yazını yazarsın.\n\n'
              '1) PDF aç\n2) Sayfada yazının başladığı yere dokun\n3) Aşağıdaki kutuya yaz: yazdıkça sayfada ilerler\n4) Sağ üstten kaydet',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _open,
              icon: const Icon(Icons.folder_open),
              label: const Text('PDF aç'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pageArea() {
    return LayoutBuilder(builder: (ctx, c) {
      _vw = c.maxWidth;
      _vh = c.maxHeight;
      final pg = _cur;
      if (pg == null) return const Center(child: CircularProgressIndicator());
      final s = _vw / pg.w;
      final w = _vw;
      final h = pg.h * s;

      final boxes = <Widget>[];
      final texts = <Widget>[];
      for (final p in paras) {
        if (p.page != _page) continue;
        final lines = wrapPara(p);
        final lh = p.fs * p.lh;
        for (var i = 0; i < lines.length; i++) {
          final ln = lines[i];
          if (ln.isEmpty) continue;
          final top = p.y + i * lh;
          if (p.box != 2) {
            final bw = measure(ln, p.serif, p.fs) + 2 * _pad;
            boxes.add(Positioned(
              left: (p.x - _pad) * s,
              top: top * s,
              width: bw * s,
              height: lh * s,
              child: ColoredBox(color: _boxColor(p.box)),
            ));
          }
          texts.add(Positioned(
            left: p.x * s,
            top: (top + (lh - _natural * p.fs) / 2) * s,
            child: Text(
              ln,
              softWrap: false,
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                fontFamily: _fontName(p.serif),
                fontSize: p.fs * s,
                color: Colors.black,
              ),
            ),
          ));
        }
      }

      final extras = <Widget>[];
      final a = _active;
      if (a != null && a.page == _page) {
        final lines = wrapPara(a);
        final lh = a.fs * a.lh;
        final li = lines.length - 1;
        final lw = measure(lines.last, a.serif, a.fs);
        extras.add(Positioned(
          left: a.x2 * s,
          top: 0,
          width: 1,
          height: h,
          child: const ColoredBox(color: Color(0x5900A0FF)),
        ));
        extras.add(Positioned(
          left: a.x * s,
          top: 0,
          width: 1,
          height: h,
          child: const ColoredBox(color: Color(0x59FF3030)),
        ));
        extras.add(Positioned(
          left: (a.x + lw) * s,
          top: (a.y + li * lh) * s,
          width: 2,
          height: lh * s,
          child: const ColoredBox(color: Color(0xFFE53935)),
        ));
      }

      return ColoredBox(
        color: const Color(0xFF424242),
        child: InteractiveViewer(
          transformationController: _tc,
          constrained: false,
          minScale: 1,
          maxScale: 6,
          child: SizedBox(
            width: w,
            height: h,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => _onTap(d.localPosition, s),
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  Positioned.fill(
                    child: ColoredBox(
                      color: Colors.white,
                      child: Image.memory(
                        pg.png,
                        fit: BoxFit.fill,
                        gaplessPlayback: true,
                      ),
                    ),
                  ),
                  ...boxes,
                  ...texts,
                  ...extras,
                ],
              ),
            ),
          ),
        ),
      );
    });
  }

  Widget _bottom() {
    final has = _active != null;
    return Material(
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _ctl,
                focusNode: _focus,
                enabled: has,
                minLines: 1,
                maxLines: 3,
                keyboardType: TextInputType.multiline,
                textCapitalization: TextCapitalization.none,
                autocorrect: false,
                onChanged: _onText,
                decoration: InputDecoration(
                  isDense: true,
                  border: const OutlineInputBorder(),
                  hintText: has
                      ? 'Buraya yaz, sayfada belirir...'
                      : 'Yazmak için sayfada bir yere dokun',
                ),
              ),
              Row(
                children: [
                  IconButton(
                    tooltip: 'Önceki sayfa',
                    icon: const Icon(Icons.chevron_left),
                    onPressed: _page > 0 ? () => _go(_page - 1) : null,
                  ),
                  TextButton(
                    onPressed: _gotoDialog,
                    child: Text('${_page + 1} / $_count${_countKnown ? '' : '…'}'),
                  ),
                  IconButton(
                    tooltip: 'Sonraki sayfa',
                    icon: const Icon(Icons.chevron_right),
                    onPressed: _page < _count - 1 ? () => _go(_page + 1) : null,
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Alt paragraf',
                    icon: const Icon(Icons.subdirectory_arrow_left),
                    onPressed: has ? _nextPara : null,
                  ),
                  IconButton(
                    tooltip: 'Bu paragrafı sil',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: has ? _deleteActive : null,
                  ),
                  IconButton(
                    tooltip: 'Ayarlar',
                    icon: const Icon(Icons.tune),
                    onPressed: _settings,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_name ?? 'PDF Yazıcı', overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'PDF aç',
            icon: const Icon(Icons.folder_open),
            onPressed: _open,
          ),
          IconButton(
            tooltip: 'PDF olarak kaydet',
            icon: const Icon(Icons.save_alt),
            onPressed: _bytes == null ? null : _saveDialog,
          ),
        ],
      ),
      body: _bytes == null
          ? _welcome()
          : Column(
              children: [
                Expanded(child: _pageArea()),
                _bottom(),
              ],
            ),
    );
  }
}

/// Basili tutunca tekrar eden ok dugmesi.
class _Hold extends StatefulWidget {
  const _Hold({required this.icon, required this.onStep});
  final IconData icon;
  final VoidCallback onStep;

  @override
  State<_Hold> createState() => _HoldState();
}

class _HoldState extends State<_Hold> {
  Timer? _d;
  Timer? _t;

  void _stop() {
    _d?.cancel();
    _t?.cancel();
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) {
        widget.onStep();
        _d = Timer(const Duration(milliseconds: 350), () {
          _t = Timer.periodic(
              const Duration(milliseconds: 60), (_) => widget.onStep());
        });
      },
      onTapUp: (_) => _stop(),
      onTapCancel: _stop,
      child: Container(
        width: 48,
        height: 44,
        margin: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.secondaryContainer,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(widget.icon),
      ),
    );
  }
}
