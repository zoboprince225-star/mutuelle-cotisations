import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

// ======================= DONNEES =======================
final S = Store();
final msg = GlobalKey<ScaffoldMessengerState>();
void toast(String t) => msg.currentState
  ?..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(t)));

const TY = {'exc': 'Exceptionnelle', 'hebdo': 'Hebdomadaire', 'mens': 'Mensuelle', 'trim': 'Trimestrielle', 'ann': 'Annuelle'};
const ROLES = ['membre', 'trésorier', 'président'];
const MOIS = ['jan', 'fév', 'mar', 'avr', 'mai', 'juin', 'juil', 'août', 'sep', 'oct', 'nov', 'déc'];

Map<String, dynamic> newAssoc(String id, String name, String cur, String logo) =>
    <String, dynamic>{'id': id, 'name': name, 'cur': cur, 'logo': logo, 'm': [], 'c': [], 'p': [], 's': [], 'x': [], 'f': [], 'h': []};

class Store extends ChangeNotifier {
  Map<String, dynamic> db = {};
  late File file;
  Future<void> load() async {
    final dir = await getApplicationDocumentsDirectory();
    file = File('${dir.path}/mutuelle.json');
    try {
      db = Map<String, dynamic>.from(jsonDecode(await file.readAsString()));
    } catch (_) {}
    if (db['a'] is! List || (db['a'] as List).isEmpty) {
      db = <String, dynamic>{'cur': 'a1', 'pin': '', 'u': '', 'a': [newAssoc('a1', 'Ma mutuelle', 'FCFA', '')]};
    }
    mig();
  }

  void mig() {
    for (final a in db['a'] as List) {
      for (final k in ['m', 'c', 'p', 's', 'x', 'f', 'h']) {
        a[k] ??= [];
      }
      a['logo'] ??= '';
      a['cur'] ??= 'FCFA';
    }
  }

  Future<void> save() async {
    await file.writeAsString(jsonEncode(db));
    notifyListeners();
  }

  Map<String, dynamic> get a {
    final l = (db['a'] as List).cast<Map<String, dynamic>>();
    return l.firstWhere((x) => x['id'] == db['cur'], orElse: () => l[0]);
  }

  List<Map<String, dynamic>> L(String k) => (a[k] as List).cast<Map<String, dynamic>>();
  String get pin => (db['pin'] ?? '') as String;
}

String uid() => DateTime.now().microsecondsSinceEpoch.toRadixString(36) + Random().nextInt(9999).toRadixString(36);
String iso(DateTime d) => d.toIso8601String().substring(0, 10);
String today() => iso(DateTime.now());
String fd(String d) => d.isEmpty ? '' : d.split('-').reversed.join('/');
num sum(Iterable l) => l.fold<num>(0, (t, e) => t + ((e['amt'] ?? 0) as num));
double pn(String s) => double.tryParse(s.replaceAll(',', '.').replaceAll(' ', '')) ?? 0;
String _a(dynamic n) {
  final x = (n ?? 0) as num;
  return x == 0 ? '' : (x == x.roundToDouble() ? x.round().toString() : x.toString());
}

String money(num n) {
  final s = n == n.roundToDouble() ? n.round().toString() : n.toStringAsFixed(2);
  final p = s.split('.');
  p[0] = p[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => ' ');
  return '${p.join(',')} ${S.a['cur']}';
}

String hp(String s) {
  var h = 5381;
  for (final c in s.runes) {
    h = ((h * 33) ^ c) & 0xFFFFFFFF;
  }
  return h.toRadixString(36);
}

String mn(dynamic id) => S.L('m').firstWhere((m) => m['id'] == id, orElse: () => <String, dynamic>{'name': '(supprimé)'})['name'] as String;
Map<String, dynamic> cot(dynamic id) => S.L('c').firstWhere((c) => c['id'] == id,
    orElse: () => <String, dynamic>{'id': '', 'label': '(supprimée)', 'm': '', 'type': 'exc', 'd': today(), 'amt': 0});
num col(String c) => sum(S.L('p').where((p) => p['c'] == c));
num pre(String c) => sum(S.L('s').where((p) => p['c'] == c));
List<Map<String, dynamic>> openC() => S.L('c').where((c) => c['done'] != true).toList();
(num, num) fin() => (sum(S.L('p')) + sum(S.L('f').where((f) => f['paid'] == true)), sum(S.L('s')) + sum(S.L('x')));
List<List<String>> memOpts() => [for (final m in S.L('m')) [m['id'] as String, m['name'] as String]];

DateTime _due(Map c, int i) {
  final b = DateTime.parse(c['d']);
  switch (c['type']) {
    case 'hebdo':
      return DateTime(b.year, b.month, b.day + 7 * i);
    case 'mens':
      return DateTime(b.year, b.month + i, b.day);
    case 'trim':
      return DateTime(b.year, b.month + 3 * i, b.day);
    case 'ann':
      return DateTime(b.year + i, b.month, b.day);
  }
  return b;
}

int periods(Map c) {
  if (c['type'] == 'exc') return 1;
  var i = 0;
  final t = today();
  while (i < 600 && iso(_due(c, i)).compareTo(t) <= 0) {
    i++;
  }
  return i < 1 ? 1 : i;
}

num expd(Map c) => ((c['amt'] ?? 0) as num) * periods(c);
String? nextDue(Map c) {
  if (c['type'] == 'exc') return null;
  var i = 0;
  final t = today();
  while (i < 600 && iso(_due(c, i)).compareTo(t) < 0) {
    i++;
  }
  return iso(_due(c, i));
}

int daysTo(String d) => DateTime.parse('${d}T00:00:00Z').difference(DateTime.parse('${today()}T00:00:00Z')).inDays;

List<Map<String, dynamic>> lateList() {
  final r = <Map<String, dynamic>>[];
  for (final c in openC()) {
    if (((c['amt'] ?? 0) as num) <= 0) continue;
    for (final m in S.L('m')) {
      if (m['id'] == c['m']) continue;
      final d = expd(c) - sum(S.L('p').where((p) => p['c'] == c['id'] && p['m'] == m['id']));
      if (d > 0) r.add({'m': m, 'c': c, 'due': d});
    }
  }
  return r;
}

int mlate(String id) => lateList().where((x) => x['m']['id'] == id).length;

bool can() {
  final u = S.L('m').where((m) => m['id'] == S.db['u']);
  return u.isEmpty || u.first['role'] != 'membre';
}

Future<void> act(String label, void Function() f) async {
  if (!can()) {
    toast('Action réservée au président ou au trésorier.');
    return;
  }
  f();
  final u = S.L('m').where((m) => m['id'] == S.db['u']);
  final h = S.L('h');
  h.insert(0, {'t': DateTime.now().toIso8601String(), 'u': u.isEmpty ? 'Appareil' : u.first['name'], 'x': label});
  if (h.length > 300) h.removeRange(300, h.length);
  await S.save();
}

// ======================= EXPORTS =======================
Future<void> shareFile(String name, List<int> bytes, String mime) async {
  final d = await getTemporaryDirectory();
  final f = File('${d.path}/$name');
  await f.writeAsBytes(bytes);
  await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: mime)]));
}

String esc(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
Future<void> xls(String name, List<String> h, List<List<String>> r) {
  final th = h.map((x) => '<th>${esc(x)}</th>').join();
  final tr = r.map((x) => '<tr>${x.map((y) => '<td>${esc(y)}</td>').join()}</tr>').join();
  return shareFile('${name.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')}.xls',
      utf8.encode('<html><head><meta charset="utf-8"></head><body><table border="1"><tr>$th</tr>$tr</table></body></html>'), 'application/vnd.ms-excel');
}

Future<void> pdfDoc(String title, List<String> h, List<List<String>> r, {String? foot}) async {
  final doc = pw.Document();
  final logo = S.a['logo'] as String;
  pw.ImageProvider? img;
  if (logo.isNotEmpty) {
    try {
      img = pw.MemoryImage(base64Decode(logo));
    } catch (_) {}
  }
  doc.addPage(pw.MultiPage(build: (c) => [
        pw.Row(children: [
          if (img != null) pw.Container(width: 40, height: 40, margin: const pw.EdgeInsets.only(right: 10), child: pw.Image(img)),
          pw.Text(S.a['name'] as String, style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
        ]),
        pw.SizedBox(height: 10),
        pw.Text(title, style: pw.TextStyle(fontSize: 14)),
        pw.SizedBox(height: 10),
        pw.Table(border: pw.TableBorder.all(width: .5), children: [
          for (var i = -1; i < r.length; i++)
            pw.TableRow(children: [
              for (final x in (i < 0 ? h : r[i]))
                pw.Padding(
                    padding: const pw.EdgeInsets.all(4),
                    child: pw.Text(x, style: pw.TextStyle(fontSize: 10, fontWeight: i < 0 ? pw.FontWeight.bold : pw.FontWeight.normal)))
            ])
        ]),
        if (foot != null) pw.Padding(padding: const pw.EdgeInsets.only(top: 12), child: pw.Text(foot)),
        pw.Padding(padding: const pw.EdgeInsets.only(top: 12), child: pw.Text('Edité le ${fd(today())}', style: pw.TextStyle(fontSize: 9))),
      ]));
  await shareFile('${title.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')}.pdf', await doc.save(), 'application/pdf');
}

const MH = ['Date', 'Cotisation', 'Pour', 'Détails', 'Montant'];
List<List<String>> mrows(String id) {
  final ps = S.L('p').where((p) => p['m'] == id).toList()..sort((x, y) => (y['d'] as String).compareTo(x['d'] as String));
  return [for (final p in ps) [fd(p['d']), cot(p['c'])['label'] as String, mn(cot(p['c'])['m']), (p['note'] ?? '') as String, money(p['amt'])]];
}

Future<void> exPdf(String id) => pdfDoc('Fiche de ${mn(id)}', MH, mrows(id), foot: 'Total : ${money(sum(S.L('p').where((p) => p['m'] == id)))}');
Future<void> exXls(String id) => xls('Membre_${mn(id)}', MH, mrows(id));
const AH = ['Date', 'Cotisation', 'Bénéficiaire', 'Type', 'Collecté', 'Presté', 'Reste'];
List<List<String>> arows() => [
      for (final c in S.L('c'))
        [fd(c['d']), c['label'] as String, mn(c['m']), TY[c['type']]!, money(col(c['id'])), money(pre(c['id'])), money(col(c['id']) - pre(c['id']))]
    ];

Future<void> receipt(String id) async {
  final p = S.L('p').where((x) => x['id'] == id);
  if (p.isEmpty) return;
  final x = p.first;
  await pdfDoc('Reçu de cotisation n° ${id.toUpperCase()}', ['Reçu de', 'Cotisation', 'Pour', 'Date', 'Montant'],
      [[mn(x['m']), cot(x['c'])['label'] as String, mn(cot(x['c'])['m']), fd(x['d']), money(x['amt'])]],
      foot: '${x['note'] ?? ''}\n\nSignature du trésorier : ______________');
}

const SH = ['Membre', 'Cotisation', 'Versé', 'Reste dû', 'Téléphone'];

({List<List<String>> ok, List<List<String>> late}) statusLists(String? cid) {
  final ok = <List<String>>[], late = <List<String>>[];
  final cots = cid == null ? openC() : [cot(cid)];
  for (final c in cots) {
    final amt = (c['amt'] ?? 0) as num;
    for (final m in S.L('m')) {
      if (m['id'] == c['m']) continue;
      final paid = sum(S.L('p').where((p) => p['c'] == c['id'] && p['m'] == m['id']));
      final need = amt > 0 ? expd(c) : 0;
      final done = amt > 0 ? paid >= need : paid > 0;
      final reste = amt > 0 && need > paid ? need - paid : 0;
      final row = <String>[m['name'] as String, c['label'] as String, money(paid), amt > 0 ? money(reste) : '', (m['tel'] ?? '') as String];
      (done ? ok : late).add(row);
    }
  }
  return (ok: ok, late: late);
}

Future<void> statusExport(BuildContext c, [String? cid]) async {
  final r = await form(c, 'Extraire la liste', [
    F('l', 'Liste', t: 'sel', init: 'late', o: [
      ['late', 'Membres à relancer'],
      ['ok', 'Membres ayant cotisé'],
      ['all', 'Les deux (avec statut)']
    ]),
    F('f', 'Format', t: 'sel', init: 'pdf', o: [
      ['pdf', 'PDF'],
      ['xls', 'Excel']
    ]),
  ], ok: 'Extraire');
  if (r == null) return;
  final s = statusLists(cid);
  final all = r['l'] == 'all';
  final List<List<String>> rows = r['l'] == 'late'
      ? s.late
      : r['l'] == 'ok'
          ? s.ok
          : [for (final x in s.late) [...x, 'À relancer'], for (final x in s.ok) [...x, 'A cotisé']];
  if (rows.isEmpty) {
    toast('Aucun membre dans cette liste.');
    return;
  }
  final head = all ? [...SH, 'Statut'] : SH;
  final what = r['l'] == 'late' ? 'Membres a relancer' : r['l'] == 'ok' ? 'Membres ayant cotise' : 'Etat des cotisations';
  final title = cid == null ? '$what (cotisations en cours)' : '$what - ${cot(cid)['label']}';
  if (r['f'] == 'xls') {
    await xls(title, head, rows);
  } else {
    await pdfDoc(title, head, rows, foot: '${rows.length} membre(s)');
  }
}

Future<void> launch_(String url) async {
  try {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {
    toast("Impossible d'ouvrir ce lien.");
  }
}

// ======================= FORMULAIRES =======================
class F {
  final String k, label, t, init;
  final List<List<String>> o;
  const F(this.k, this.label, {this.t = 'text', this.init = '', this.o = const []});
}

Future<bool> askYes(BuildContext c, String q) async =>
    await showDialog<bool>(
        context: c,
        builder: (d) => AlertDialog(content: Text(q), actions: [
              TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Non')),
              FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Oui')),
            ])) ??
    false;

Future<Map<String, String>?> form(BuildContext ctx, String title, List<F> fs,
    {String ok = 'Enregistrer', String? Function(Map<String, String>)? check}) {
  final v = {for (final f in fs) f.k: f.init};
  final cs = {
    for (final f in fs)
      if (['text', 'num', 'pass', 'phone'].contains(f.t)) f.k: TextEditingController(text: f.init)
  };
  String? err;
  return showModalBottomSheet<Map<String, String>>(
      context: ctx,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(builder: (c, ss) {
            return Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(c).viewInsets.bottom),
                child: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(title, style: Theme.of(c).textTheme.titleLarge),
                  const SizedBox(height: 12),
                  for (final f in fs) Padding(padding: const EdgeInsets.only(bottom: 12), child: _field(c, f, v, cs, ss)),
                  if (err != null)
                    Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(err!, style: TextStyle(color: Theme.of(c).colorScheme.error))),
                  FilledButton(
                      onPressed: () {
                        cs.forEach((k, t) => v[k] = t.text.trim());
                        final e = check?.call(v);
                        if (e != null) {
                          ss(() => err = e);
                          return;
                        }
                        Navigator.pop(c, v);
                      },
                      child: Text(ok)),
                ])));
          }));
}

Widget _field(BuildContext c, F f, Map<String, String> v, Map<String, TextEditingController> cs, StateSetter ss) {
  switch (f.t) {
    case 'date':
      return OutlinedButton.icon(
          icon: const Icon(Icons.event),
          label: Text('${f.label} : ${fd(v[f.k]!)}'),
          onPressed: () async {
            final d = await showDatePicker(
                context: c, initialDate: DateTime.tryParse(v[f.k]!) ?? DateTime.now(), firstDate: DateTime(2000), lastDate: DateTime(2100));
            if (d != null) ss(() => v[f.k] = iso(d));
          });
    case 'sel':
      return DropdownMenu<String>(
          expandedInsets: EdgeInsets.zero,
          label: Text(f.label),
          enableFilter: true,
          requestFocusOnTap: true,
          initialSelection: f.init.isEmpty ? null : f.init,
          dropdownMenuEntries: [for (final o in f.o) DropdownMenuEntry<String>(value: o[0], label: o[1])],
          onSelected: (x) => v[f.k] = x ?? '');
    case 'check':
      return CheckboxListTile(
          contentPadding: EdgeInsets.zero, title: Text(f.label), value: v[f.k] == '1', onChanged: (x) => ss(() => v[f.k] = x == true ? '1' : '0'));
    case 'img':
      return Row(children: [
        if (v[f.k]!.isNotEmpty) Padding(padding: const EdgeInsets.only(right: 12), child: Image.memory(base64Decode(v[f.k]!), width: 48, height: 48)),
        Expanded(
            child: OutlinedButton.icon(
                icon: const Icon(Icons.image),
                label: Text(f.label),
                onPressed: () async {
                  final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 200, maxHeight: 200, imageQuality: 70);
                  if (x != null) {
                    final b = await x.readAsBytes();
                    ss(() => v[f.k] = base64Encode(b));
                  }
                }))
      ]);
    default:
      return TextField(
          controller: cs[f.k],
          obscureText: f.t == 'pass',
          keyboardType: f.t == 'num'
              ? const TextInputType.numberWithOptions(decimal: true)
              : f.t == 'phone'
                  ? TextInputType.phone
                  : f.t == 'pass'
                      ? TextInputType.number
                      : TextInputType.text,
          decoration: InputDecoration(labelText: f.label, border: const OutlineInputBorder()));
  }
}

String? _montant(Map<String, String> v) => pn(v['amt']!) <= 0 ? 'Saisissez un montant.' : null;

Future<void> payForm(BuildContext c, [String? cid]) async {
  final oc = openC();
  if (S.L('m').isEmpty || oc.isEmpty) {
    toast('Il faut au moins un membre et une cotisation en cours.');
    return;
  }
  final first = (cid ?? oc.first['id']) as String;
  final r = await form(c, 'Enregistrer une cotisation', [
    F('d', 'Date', t: 'date', init: today()),
    F('m', 'Membre (tapez pour rechercher)', t: 'sel', o: memOpts()),
    F('c', 'Cotisation', t: 'sel', init: first, o: [for (final x in oc) [x['id'] as String, '${x['label']} (${mn(x['m'])})']]),
    F('amt', 'Montant', t: 'num', init: _a(cot(first)['amt'])),
    F('note', 'Détails'),
  ], check: (v) => v['m']!.isEmpty ? 'Choisissez un membre.' : _montant(v));
  if (r == null) return;
  final id = uid();
  await act('Versement enregistré', () => S.L('p').add({'id': id, 'd': r['d'], 'm': r['m'], 'c': r['c'], 'amt': pn(r['amt']!), 'note': r['note']}));
  if (c.mounted && S.L('p').any((p) => p['id'] == id) && await askYes(c, 'Versement enregistré. Imprimer le reçu ?')) receipt(id);
}

Future<void> prestForm(BuildContext c, [String? cid]) async {
  final o = openC().where((x) => col(x['id']) - pre(x['id']) > 0).toList();
  if (o.isEmpty) {
    toast('Aucun fonds à verser pour le moment.');
    return;
  }
  final first = (cid != null && o.any((x) => x['id'] == cid)) ? cid : o.first['id'] as String;
  final r = await form(c, 'Prester un membre', [
    F('c', 'Cotisation', t: 'sel', init: first, o: [for (final x in o) [x['id'] as String, x['label'] as String]]),
    F('d', 'Date', t: 'date', init: today()),
    F('amt', 'Montant versé', t: 'num', init: _a(col(first) - pre(first))),
    F('note', 'Note'),
    F('done', 'Clôturer la cotisation après le versement', t: 'check', init: '0'),
  ], ok: 'Verser les fonds', check: _montant);
  if (r == null) return;
  final x = cot(r['c']);
  final amt = pn(r['amt']!);
  if (amt > col(x['id']) - pre(x['id']) && c.mounted && !await askYes(c, 'Ce montant dépasse les fonds collectés. Continuer ?')) return;
  await act('Prestation versée', () {
    S.L('s').add({'id': uid(), 'd': r['d'], 'c': x['id'], 'm': x['m'], 'amt': amt, 'note': r['note']});
    if (r['done'] == '1') x['done'] = true;
  });
}

Future<void> newCotForm(BuildContext c) async {
  if (S.L('m').isEmpty) {
    toast("Ajoutez d'abord des membres.");
    return;
  }
  final r = await form(c, 'Nouvelle cotisation', [
    F('d', 'Date', t: 'date', init: today()),
    F('label', 'Libellé (ex. Mariage de Fabrice)'),
    F('m', 'Presté (bénéficiaire)', t: 'sel', o: memOpts()),
    F('type', 'Type', t: 'sel', init: 'exc', o: [for (final e in TY.entries) [e.key, e.value]]),
    F('amt', 'Montant par membre (facultatif)', t: 'num'),
  ], ok: 'Créer la cotisation', check: (v) => v['label']!.isEmpty ? 'Saisissez un libellé.' : v['m']!.isEmpty ? 'Choisissez le bénéficiaire.' : null);
  if (r == null) return;
  await act('Cotisation créée', () => S.L('c').add({'id': uid(), 'd': r['d'], 'label': r['label'], 'm': r['m'], 'type': r['type'], 'amt': pn(r['amt']!), 'done': false}));
}

Future<void> memForm(BuildContext c, [Map<String, dynamic>? m]) async {
  final r = await form(c, m == null ? 'Nouveau membre' : 'Modifier le membre', [
    F('name', 'Nom et prénoms', init: m?['name'] ?? ''),
    F('tel', 'Téléphone (avec indicatif, ex. +225...)', t: 'phone', init: m?['tel'] ?? ''),
    F('d', "Date d'adhésion", t: 'date', init: m?['d'] ?? today()),
    F('role', 'Rôle', t: 'sel', init: m?['role'] ?? 'membre', o: [for (final x in ROLES) [x, x]]),
  ], check: (v) {
    if (v['name']!.isEmpty) return 'Saisissez un nom.';
    if (S.L('m').any((x) => x['id'] != m?['id'] && (x['name'] as String).toLowerCase() == v['name']!.toLowerCase())) return 'Ce membre existe déjà.';
    return null;
  });
  if (r == null) return;
  await act('Membre ajouté ou modifié', () {
    if (m != null) {
      m.addAll({'name': r['name'], 'tel': r['tel'], 'd': r['d'], 'role': r['role']});
    } else {
      S.L('m').add({'id': uid(), 'name': r['name'], 'tel': r['tel'], 'd': r['d'], 'role': r['role']});
    }
  });
}

Future<void> expForm(BuildContext c) async {
  final r = await form(c, 'Nouvelle dépense', [F('d', 'Date', t: 'date', init: today()), F('label', 'Motif'), F('amt', 'Montant', t: 'num')],
      check: (v) => v['label']!.isEmpty ? 'Saisissez un motif.' : _montant(v));
  if (r == null) return;
  await act('Dépense ajoutée', () => S.L('x').add({'id': uid(), 'd': r['d'], 'label': r['label'], 'amt': pn(r['amt']!)}));
}

Future<void> fineForm(BuildContext c) async {
  if (S.L('m').isEmpty) {
    toast("Ajoutez d'abord des membres.");
    return;
  }
  final r = await form(c, 'Nouvelle amende', [
    F('d', 'Date', t: 'date', init: today()),
    F('m', 'Membre', t: 'sel', o: memOpts()),
    F('label', 'Motif (retard, absence...)'),
    F('amt', 'Montant', t: 'num'),
  ], check: (v) => v['m']!.isEmpty ? 'Choisissez un membre.' : v['label']!.isEmpty ? 'Saisissez un motif.' : _montant(v));
  if (r == null) return;
  await act('Amende ajoutée', () => S.L('f').add({'id': uid(), 'd': r['d'], 'm': r['m'], 'label': r['label'], 'amt': pn(r['amt']!), 'paid': false}));
}

Future<void> assocForm(BuildContext c, [Map<String, dynamic>? a]) async {
  final r = await form(c, a == null ? 'Nouvelle association' : "Modifier l'association", [
    F('name', 'Nom', init: a?['name'] ?? ''),
    F('cur', 'Devise', init: a?['cur'] ?? 'FCFA'),
    F('logo', 'Choisir un logo / une image', t: 'img', init: a?['logo'] ?? ''),
  ], check: (v) => v['name']!.isEmpty ? 'Saisissez un nom.' : null);
  if (r == null) return;
  if (a != null) {
    a.addAll({'name': r['name'], 'cur': r['cur']!.isEmpty ? 'FCFA' : r['cur'], 'logo': r['logo']});
  } else {
    final n = newAssoc(uid(), r['name']!, r['cur']!.isEmpty ? 'FCFA' : r['cur']!, r['logo']!);
    (S.db['a'] as List).add(n);
    S.db['cur'] = n['id'];
  }
  await S.save();
}

Future<void> pinForm(BuildContext c) async {
  final r = await form(c, 'Code PIN', [
    if (S.pin.isNotEmpty) const F('old', 'Code actuel', t: 'pass'),
    const F('new', 'Nouveau code (4 à 6 chiffres, vide pour retirer)', t: 'pass'),
  ], check: (v) {
    if (S.pin.isNotEmpty && hp(v['old']!) != S.pin) return 'Code actuel incorrect.';
    if (v['new']!.isNotEmpty && !RegExp(r'^\d{4,6}$').hasMatch(v['new']!)) return 'Le code doit avoir 4 à 6 chiffres.';
    return null;
  });
  if (r == null) return;
  S.db['pin'] = r['new']!.isEmpty ? '' : hp(r['new']!);
  await S.save();
}

Future<void> userForm(BuildContext c) async {
  final r = await form(c, 'Utilisateur de cet appareil', [
    F('u', 'Utilisateur', t: 'sel', init: (S.db['u'] ?? '') as String, o: [
      ['', 'Non défini (tous les droits)'],
      ...memOpts()
    ]),
    if (S.pin.isNotEmpty) const F('pin', 'Code PIN', t: 'pass'),
  ], check: (v) => S.pin.isNotEmpty && hp(v['pin']!) != S.pin ? 'Code incorrect.' : null);
  if (r == null) return;
  S.db['u'] = r['u'];
  await S.save();
}

Future<void> backup() => shareFile('mutuelle-sauvegarde-${today()}.json', utf8.encode(jsonEncode(S.db)), 'application/json');

Future<void> restore(BuildContext c) async {
  var txt = '';
  try {
    final r = await openFile();
    if (r == null) return;
    txt = utf8.decode(await r.readAsBytes(), allowMalformed: true);
  } catch (e) {
    toast('Lecture du fichier impossible : $e');
    return;
  }
  dynamic d;
  try {
    txt = txt.replaceAll('\uFEFF', '').trim();
    final i = txt.indexOf('{'), j = txt.lastIndexOf('}');
    d = jsonDecode(i >= 0 && j > i ? txt.substring(i, j + 1) : txt);
  } catch (e) {
    toast("Ce fichier n'est pas une sauvegarde (${txt.length} caractères lus).");
    return;
  }
  if (d is Map && d['a'] is! List && d['m'] is List) {
    d = <String, dynamic>{'cur': d['id'] ?? 'a1', 'a': [d]};
  }
  if (d is! Map || d['a'] is! List || (d['a'] as List).isEmpty) {
    toast('Ce fichier ne contient pas de données de mutuelle.');
    return;
  }
  if (!c.mounted) return;
  if (!await askYes(c, 'Remplacer toutes les données actuelles ?')) return;
  try {
    S.db = Map<String, dynamic>.from(d);
    S.mig();
    await S.save();
    toast('Données restaurées.');
  } catch (e) {
    toast('Restauration échouée : $e');
  }
}

// ======================= INTERFACE =======================
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ErrorWidget.builder = (d) => Directionality(
      textDirection: TextDirection.ltr,
      child: Material(
          color: Colors.white,
          child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(12, 48, 12, 12),
              child: Text('Erreur : ${d.exception}\n\n${d.stack}', style: const TextStyle(fontSize: 11, color: Colors.red)))));
  try {
    await S.load();
  } catch (e, st) {
    runApp(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 48, 12, 12),
                child: Text('Erreur au démarrage : $e\n\n$st', style: const TextStyle(fontSize: 11, color: Colors.red))))));
    return;
  }
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext c) => MaterialApp(
      title: 'Mutuelle',
      scaffoldMessengerKey: msg,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0B4F45))),
      home: const Root());
}

Widget logoW(Map a, double s) {
  final l = (a['logo'] ?? '') as String;
  if (l.isNotEmpty) {
    try {
      return ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.memory(base64Decode(l), width: s, height: s, fit: BoxFit.cover));
    } catch (_) {}
  }
  return Icon(Icons.groups, size: s * .8);
}

Widget kv(String k, String v) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Flexible(child: Text(k)), Text(v, style: const TextStyle(fontWeight: FontWeight.bold))]));

class Root extends StatefulWidget {
  const Root({super.key});
  @override
  State<Root> createState() => _RootS();
}

class _RootS extends State<Root> with WidgetsBindingObserver {
  bool locked = S.pin.isNotEmpty;
  int tab = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused && S.pin.isNotEmpty) setState(() => locked = true);
  }

  @override
  Widget build(BuildContext c) {
    if (locked) return LockPage(onOk: () => setState(() => locked = false));
    return ListenableBuilder(
        listenable: S,
        builder: (c, _) {
          final cs = Theme.of(c).colorScheme;
          return Scaffold(
              appBar: AppBar(
                  backgroundColor: cs.primary,
                  foregroundColor: cs.onPrimary,
                  leading: Padding(padding: const EdgeInsets.all(8), child: logoW(S.a, 36)),
                  title: Text(S.a['name']),
                  actions: [
                    PopupMenuButton<String>(
                        icon: const Icon(Icons.swap_horiz),
                        tooltip: 'Changer d\'association',
                        onSelected: (id) {
                          S.db['cur'] = id;
                          S.save();
                        },
                        itemBuilder: (_) => [for (final a in S.db['a'] as List) PopupMenuItem(value: a['id'] as String, child: Text(a['name']))])
                  ]),
              body: [const HomeTab(), const MembersTab(), const RepTab(), const SetTab()][tab],
              bottomNavigationBar: NavigationBar(selectedIndex: tab, onDestinationSelected: (i) => setState(() => tab = i), destinations: const [
                NavigationDestination(icon: Icon(Icons.home), label: 'Accueil'),
                NavigationDestination(icon: Icon(Icons.people), label: 'Membres'),
                NavigationDestination(icon: Icon(Icons.bar_chart), label: 'Rapport'),
                NavigationDestination(icon: Icon(Icons.settings), label: 'Paramètres'),
              ]));
        });
  }
}

class LockPage extends StatefulWidget {
  final VoidCallback onOk;
  const LockPage({super.key, required this.onOk});
  @override
  State<LockPage> createState() => _LockS();
}

class _LockS extends State<LockPage> {
  final t = TextEditingController();
  String? err;
  @override
  Widget build(BuildContext c) => Scaffold(
      body: Center(
          child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.lock, size: 48),
                const SizedBox(height: 12),
                TextField(
                    controller: t,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    decoration: InputDecoration(labelText: 'Code PIN', errorText: err, border: const OutlineInputBorder())),
                const SizedBox(height: 12),
                FilledButton(
                    onPressed: () {
                      if (hp(t.text) == S.pin) {
                        widget.onOk();
                      } else {
                        setState(() => err = 'Code incorrect.');
                        t.clear();
                      }
                    },
                    child: const Text('Ouvrir'))
              ]))));
}

class HomeTab extends StatelessWidget {
  const HomeTab({super.key});
  @override
  Widget build(BuildContext c) {
    final f = fin();
    final cs = Theme.of(c).colorScheme;
    Widget btn(IconData i, String t, VoidCallback p) => FilledButton.tonalIcon(onPressed: p, icon: Icon(i), label: Text(t));
    final up = [for (final x in openC()) if (nextDue(x) != null && daysTo(nextDue(x)!) <= 7) x];
    final late = lateList();
    return ListView(padding: const EdgeInsets.all(16), children: [
      Card(
          color: cs.primary,
          child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Solde disponible', style: TextStyle(color: cs.onPrimary.withAlpha(200))),
                Text(money(f.$1 - f.$2), style: TextStyle(color: cs.onPrimary, fontSize: 30, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Text('Entrées ${money(f.$1)}   ·   Sorties ${money(f.$2)}', style: TextStyle(color: cs.onPrimary)),
              ]))),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        btn(Icons.payments, 'Enregistrer une cotisation', () => payForm(c)),
        btn(Icons.card_giftcard, 'Prester un membre', () => prestForm(c)),
        btn(Icons.add_circle, 'Nouvelle cotisation', () => newCotForm(c)),
        btn(Icons.receipt_long, 'Caisse', () => Navigator.push(c, MaterialPageRoute(builder: (_) => const CaissePage()))),
        btn(Icons.campaign, 'Relances', () => Navigator.push(c, MaterialPageRoute(builder: (_) => const RelPage()))),
        btn(Icons.save_alt, 'Sauvegarder', backup),
        btn(Icons.restore, 'Restaurer', () => restore(c)),
      ]),
      if (up.isNotEmpty || late.isNotEmpty)
        Card(
            shape: RoundedRectangleBorder(side: const BorderSide(color: Colors.orange), borderRadius: BorderRadius.circular(12)),
            child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('À surveiller', style: TextStyle(fontWeight: FontWeight.bold)),
                  for (final x in up) Text('${x['label']} : échéance ${daysTo(nextDue(x)!) <= 0 ? "aujourd'hui" : "dans ${daysTo(nextDue(x)!)} j"} (${fd(nextDue(x)!)})'),
                  if (late.isNotEmpty) Text('${late.length} versement(s) en retard'),
                ]))),
      const SizedBox(height: 8),
      Text('Cotisations en cours (${openC().length})', style: Theme.of(c).textTheme.titleMedium),
      if (openC().isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('Aucune cotisation en cours. Créez-en une pour commencer.')),
      for (final x in openC()) CotCard(x),
    ]);
  }
}

class CotCard extends StatelessWidget {
  final Map<String, dynamic> x;
  const CotCard(this.x, {super.key});
  @override
  Widget build(BuildContext c) {
    final k = col(x['id']);
    final e = ((x['amt'] ?? 0) as num) > 0 ? expd(x) * S.L('m').length : 0;
    final nd = nextDue(x);
    return Card(
        child: InkWell(
            onTap: () => Navigator.push(c, MaterialPageRoute(builder: (_) => CotPage(x['id']))),
            child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    Flexible(child: Text(x['label'], style: const TextStyle(fontWeight: FontWeight.bold))),
                    Chip(label: Text(TY[x['type']]!), visualDensity: VisualDensity.compact)
                  ]),
                  Text('Pour ${mn(x['m'])} · ${fd(x['d'])}${nd != null ? ' · échéance ${fd(nd)}' : ''}'),
                  Text('Collecté ${money(k)}${e > 0 ? ' / Objectif ${money(e)}' : ''}'),
                  if (e > 0) Padding(padding: const EdgeInsets.only(top: 6), child: LinearProgressIndicator(value: (k / e).clamp(0, 1).toDouble())),
                ]))));
  }
}

class CotPage extends StatelessWidget {
  final String id;
  const CotPage(this.id, {super.key});
  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: S,
      builder: (c, _) {
        final ct = S.L('c').where((x) => x['id'] == id);
        if (ct.isEmpty) return Scaffold(appBar: AppBar(), body: const Center(child: Text('Cotisation supprimée')));
        final x = ct.first;
        final ps = S.L('p').where((p) => p['c'] == id).toList();
        final amt = (x['amt'] ?? 0) as num;
        return Scaffold(
            appBar: AppBar(title: Text(x['label'])),
            body: ListView(padding: const EdgeInsets.all(16), children: [
              Text('${TY[x['type']]} · Pour ${mn(x['m'])} · ${fd(x['d'])}${amt > 0 ? ' · ${money(amt)}/membre' : ''}'),
              Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [kv('Collecté', money(col(id))), kv('Presté', money(pre(id))), kv('Reste', money(col(id) - pre(id)))]))),
              Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton.tonal(onPressed: () => payForm(c, id), child: const Text('+ Versement')),
                FilledButton.tonal(onPressed: () => prestForm(c, id), child: const Text('Prester')),
                FilledButton.tonal(onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => RelPage(cid: id))), child: const Text('Relancer')),
                FilledButton.tonal(onPressed: () => statusExport(c, id), child: const Text('Extraire les listes')),
                FilledButton.tonal(onPressed: () => act('Cotisation clôturée ou rouverte', () => x['done'] = x['done'] != true), child: Text(x['done'] == true ? 'Rouvrir' : 'Clôturer')),
                FilledButton.tonal(
                    onPressed: () async {
                      if (await askYes(c, 'Supprimer cette cotisation, ses versements et ses prestations ?')) {
                        await act('Cotisation supprimée', () {
                          S.L('c').removeWhere((q) => q['id'] == id);
                          S.L('p').removeWhere((q) => q['c'] == id);
                          S.L('s').removeWhere((q) => q['c'] == id);
                        });
                      }
                    },
                    child: const Text('Supprimer')),
              ]),
              const SizedBox(height: 12),
              Text('Versements (${ps.length})', style: Theme.of(c).textTheme.titleMedium),
              for (final p in ps)
                ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text('${mn(p['m'])} · ${money(p['amt'])}'),
                    subtitle: Text(fd(p['d']) + ((p['note'] ?? '').toString().isEmpty ? '' : ' · ${p['note']}')),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(icon: const Icon(Icons.receipt_long), onPressed: () => receipt(p['id'])),
                      IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            if (await askYes(c, 'Supprimer ce versement ?')) act('Versement supprimé', () => S.L('p').removeWhere((q) => q['id'] == p['id']));
                          }),
                    ])),
            ]));
      });
}

class MembersTab extends StatefulWidget {
  const MembersTab({super.key});
  @override
  State<MembersTab> createState() => _MembS();
}

class _MembS extends State<MembersTab> {
  String q = '';
  @override
  Widget build(BuildContext c) {
    final l = S.L('m').where((m) => (m['name'] as String).toLowerCase().contains(q.toLowerCase())).toList();
    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [
        Expanded(child: TextField(onChanged: (x) => setState(() => q = x), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Rechercher un membre', border: OutlineInputBorder()))),
        const SizedBox(width: 8),
        IconButton.filled(onPressed: () => memForm(c), icon: const Icon(Icons.add)),
      ]),
      if (l.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Aucun membre. Touchez + pour en ajouter.')),
      for (final m in l)
        Card(
            child: ListTile(
                title: Text(m['name']),
                subtitle: Text('${m['tel'] ?? ''}${m['role'] != null && m['role'] != 'membre' ? ' · ${m['role']}' : ''} · Versé ${money(sum(S.L('p').where((p) => p['m'] == m['id'])))}'),
                trailing: Chip(label: Text(mlate(m['id']) > 0 ? '${mlate(m['id'])} en retard' : 'À jour'), visualDensity: VisualDensity.compact),
                onTap: () => Navigator.push(c, MaterialPageRoute(builder: (_) => MemberPage(m['id']))))),
    ]);
  }
}

class MemberPage extends StatelessWidget {
  final String id;
  const MemberPage(this.id, {super.key});
  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: S,
      builder: (c, _) {
        final ms = S.L('m').where((m) => m['id'] == id);
        if (ms.isEmpty) return Scaffold(appBar: AppBar(), body: const Center(child: Text('Membre supprimé')));
        final m = ms.first;
        final rows = mrows(id);
        final got = sum(S.L('s').where((s) => s['m'] == id));
        return Scaffold(
            appBar: AppBar(title: Text(m['name'])),
            body: ListView(padding: const EdgeInsets.all(16), children: [
              Card(
                  child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(children: [
                        kv('Statut', mlate(id) > 0 ? '${mlate(id)} en retard' : 'À jour'),
                        kv('Rôle', m['role'] ?? 'membre'),
                        kv('Total versé', money(sum(S.L('p').where((p) => p['m'] == id)))),
                        kv('Participations', '${rows.length}'),
                        kv('Prestations reçues', money(got)),
                      ]))),
              Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton.tonalIcon(onPressed: () => exPdf(id), icon: const Icon(Icons.picture_as_pdf), label: const Text('PDF')),
                FilledButton.tonalIcon(onPressed: () => exXls(id), icon: const Icon(Icons.table_chart), label: const Text('Excel')),
                FilledButton.tonal(onPressed: () => memForm(c, m), child: const Text('Modifier')),
                FilledButton.tonal(
                    onPressed: () async {
                      if (await askYes(c, 'Supprimer ce membre ? Ses versements resteront dans les comptes.')) {
                        await act('Membre supprimé', () => S.L('m').removeWhere((x) => x['id'] == id));
                      }
                    },
                    child: const Text('Supprimer')),
              ]),
              const SizedBox(height: 12),
              Text('Prestations auxquelles il a participé', style: Theme.of(c).textTheme.titleMedium),
              for (final r in rows) ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text('${r[1]} (pour ${r[2]})'), subtitle: Text(r[0]), trailing: Text(r[4])),
            ]));
      });
}

class RepTab extends StatefulWidget {
  const RepTab({super.key});
  @override
  State<RepTab> createState() => _RepS();
}

class _RepS extends State<RepTab> {
  bool ind = true;
  String rm = '';
  @override
  Widget build(BuildContext c) {
    return ListView(padding: const EdgeInsets.all(16), children: [
      SegmentedButton<bool>(
          segments: const [ButtonSegment(value: true, label: Text('Individuel')), ButtonSegment(value: false, label: Text('Association'))],
          selected: {ind},
          onSelectionChanged: (s) => setState(() => ind = s.first)),
      const SizedBox(height: 12),
      ...(ind ? _ind(c) : _ass(c)),
    ]);
  }

  List<Widget> _ind(BuildContext c) {
    final ms = S.L('m');
    if (ms.isEmpty) return [const Text('Aucun membre.')];
    if (!ms.any((m) => m['id'] == rm)) rm = ms.first['id'];
    final rows = mrows(rm);
    final got = sum(S.L('s').where((s) => s['m'] == rm));
    final t = sum(S.L('p').where((p) => p['m'] == rm));
    return [
      DropdownMenu<String>(
          key: ValueKey(rm),
          expandedInsets: EdgeInsets.zero,
          initialSelection: rm,
          enableFilter: true,
          requestFocusOnTap: true,
          dropdownMenuEntries: [for (final o in memOpts()) DropdownMenuEntry(value: o[0], label: o[1])],
          onSelected: (x) => setState(() => rm = x ?? rm)),
      Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [kv('Versé', money(t)), kv('Reçu (prestations)', money(got)), kv('Bilan net', money(got - t))]))),
      Wrap(spacing: 8, children: [
        FilledButton.tonalIcon(onPressed: () => exPdf(rm), icon: const Icon(Icons.picture_as_pdf), label: const Text('PDF')),
        FilledButton.tonalIcon(onPressed: () => exXls(rm), icon: const Icon(Icons.table_chart), label: const Text('Excel')),
      ]),
      for (final r in rows) ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text('${r[1]} (pour ${r[2]})'), subtitle: Text(r[0]), trailing: Text(r[4])),
    ];
  }

  List<Widget> _ass(BuildContext c) {
    final f = fin();
    final now = DateTime.now();
    final ms = <MapEntry<String, num>>[];
    for (var i = 5; i >= 0; i--) {
      final d = DateTime(now.year, now.month - i, 1);
      final k = iso(d).substring(0, 7);
      ms.add(MapEntry(MOIS[d.month - 1], sum(S.L('p').where((p) => (p['d'] as String).startsWith(k)))));
    }
    final mm = max<num>(1, ms.map((e) => e.value).reduce(max));
    final mx = max<num>(1, S.L('c').fold<num>(0, (t, x) => max(t, col(x['id']))));
    final top = [for (final m in S.L('m')) MapEntry(m['name'] as String, sum(S.L('p').where((p) => p['m'] == m['id'])))]..sort((a, b) => b.value.compareTo(a.value));
    final cs = Theme.of(c).colorScheme;
    return [
      Card(
          child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(children: [
                kv('Membres', '${S.L('m').length}'),
                kv('Cotisations', '${S.L('c').length} (${openC().length} en cours)'),
                kv('Cotisations collectées', money(sum(S.L('p')))),
                kv('Amendes encaissées', money(sum(S.L('f').where((x) => x['paid'] == true)))),
                kv('Prestations', money(sum(S.L('s')))),
                kv('Dépenses', money(sum(S.L('x')))),
                kv('Solde', money(f.$1 - f.$2)),
              ]))),
      Text('Collecte des 6 derniers mois', style: Theme.of(c).textTheme.titleMedium),
      const SizedBox(height: 8),
      SizedBox(
          height: 120,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (final e in ms)
              Expanded(
                  child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                Container(height: max(2.0, e.value / mm * 80), margin: const EdgeInsets.symmetric(horizontal: 6), decoration: BoxDecoration(color: cs.primary, borderRadius: BorderRadius.circular(4))),
                Text(e.key, style: const TextStyle(fontSize: 11)),
              ]))
          ])),
      const SizedBox(height: 12),
      Text('Par cotisation', style: Theme.of(c).textTheme.titleMedium),
      for (final x in S.L('c'))
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              kv(x['label'], money(col(x['id']))),
              LinearProgressIndicator(value: (col(x['id']) / mx).clamp(0, 1).toDouble()),
            ])),
      const SizedBox(height: 12),
      Text('Plus gros contributeurs', style: Theme.of(c).textTheme.titleMedium),
      for (final e in top.take(5)) kv(e.key, money(e.value)),
      const SizedBox(height: 12),
      Wrap(spacing: 8, children: [
        FilledButton.tonalIcon(
            onPressed: () => pdfDoc("Bilan de l'association", AH, arows(), foot: 'Solde : ${money(f.$1 - f.$2)}'),
            icon: const Icon(Icons.picture_as_pdf),
            label: const Text('PDF')),
        FilledButton.tonalIcon(onPressed: () => xls('Association', AH, arows()), icon: const Icon(Icons.table_chart), label: const Text('Excel')),
        FilledButton.tonalIcon(onPressed: () => statusExport(c), icon: const Icon(Icons.fact_check), label: const Text('Listes cotisé / à relancer')),
      ]),
    ];
  }
}

class SetTab extends StatelessWidget {
  const SetTab({super.key});
  @override
  Widget build(BuildContext c) {
    final al = S.db['a'] as List;
    final u = S.L('m').where((m) => m['id'] == S.db['u']);
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text('Associations', style: Theme.of(c).textTheme.titleMedium),
      for (final a in al)
        Card(
            child: ListTile(
                leading: logoW(a, 40),
                title: Text(a['name']),
                subtitle: Text(a['id'] == S.db['cur'] ? 'Active' : 'Touchez pour utiliser'),
                onTap: () {
                  S.db['cur'] = a['id'];
                  S.save();
                },
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(icon: const Icon(Icons.edit), onPressed: () => assocForm(c, a)),
                  if (al.length > 1)
                    IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          if (await askYes(c, 'Supprimer cette association et toutes ses données ?')) {
                            al.removeWhere((x) => x['id'] == a['id']);
                            S.db['cur'] = (al.first as Map)['id'];
                            S.save();
                          }
                        }),
                ]))),
      OutlinedButton.icon(onPressed: () => assocForm(c), icon: const Icon(Icons.add), label: const Text('Nouvelle association')),
      const Divider(height: 32),
      Text('Sécurité et accès', style: Theme.of(c).textTheme.titleMedium),
      ListTile(leading: const Icon(Icons.lock), title: const Text('Code PIN'), subtitle: Text(S.pin.isEmpty ? 'Désactivé' : 'Activé'), onTap: () => pinForm(c)),
      ListTile(
          leading: const Icon(Icons.person),
          title: const Text('Utilisateur de cet appareil'),
          subtitle: Text(u.isEmpty ? 'Non défini (tous les droits)' : '${u.first['name']} (${u.first['role'] ?? 'membre'})'),
          onTap: () => userForm(c)),
      ListTile(leading: const Icon(Icons.history), title: const Text('Historique des modifications'), onTap: () => Navigator.push(c, MaterialPageRoute(builder: (_) => const HistPage()))),
      const Divider(height: 32),
      Text('Données', style: Theme.of(c).textTheme.titleMedium),
      ListTile(leading: const Icon(Icons.save_alt), title: const Text('Sauvegarder'), subtitle: const Text('Crée un fichier de secours à partager ou enregistrer'), onTap: backup),
      ListTile(leading: const Icon(Icons.restore), title: const Text('Restaurer'), subtitle: const Text('Depuis un fichier de sauvegarde'), onTap: () => restore(c)),
      const Padding(padding: EdgeInsets.all(12), child: Text('Toutes les données restent sur cet appareil, sans connexion internet. Faites une sauvegarde régulière.')),
    ]);
  }
}

class HistPage extends StatelessWidget {
  const HistPage({super.key});
  @override
  Widget build(BuildContext c) {
    final h = S.L('h');
    return Scaffold(
        appBar: AppBar(title: const Text('Historique')),
        body: h.isEmpty
            ? const Center(child: Text('Aucune modification enregistrée.'))
            : ListView(children: [
                for (final e in h)
                  ListTile(dense: true, title: Text(e['x']), subtitle: Text('${e['u']} · ${fd((e['t'] as String).substring(0, 10))} ${(e['t'] as String).substring(11, 16)}'))
              ]));
  }
}

class CaissePage extends StatelessWidget {
  const CaissePage({super.key});
  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: S,
      builder: (c, _) => Scaffold(
          appBar: AppBar(title: const Text('Caisse')),
          body: ListView(padding: const EdgeInsets.all(16), children: [
            Wrap(spacing: 8, children: [
              FilledButton.tonal(onPressed: () => expForm(c), child: const Text('+ Dépense')),
              FilledButton.tonal(onPressed: () => fineForm(c), child: const Text('+ Amende')),
            ]),
            const SizedBox(height: 12),
            Text('Amendes', style: Theme.of(c).textTheme.titleMedium),
            if (S.L('f').isEmpty) const Text('Aucune amende.'),
            for (final f in S.L('f'))
              ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${mn(f['m'])} · ${money(f['amt'])}'),
                  subtitle: Text('${f['label']} · ${fd(f['d'])}'),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    FilledButton.tonal(onPressed: () => act('Amende encaissée ou annulée', () => f['paid'] = f['paid'] != true), child: Text(f['paid'] == true ? 'Payée' : 'Encaisser')),
                    IconButton(icon: const Icon(Icons.delete_outline), onPressed: () async {
                      if (await askYes(c, 'Supprimer cette amende ?')) act('Amende supprimée', () => S.L('f').removeWhere((q) => q['id'] == f['id']));
                    }),
                  ])),
            const SizedBox(height: 12),
            Text('Dépenses', style: Theme.of(c).textTheme.titleMedium),
            if (S.L('x').isEmpty) const Text('Aucune dépense.'),
            for (final x in S.L('x'))
              ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${x['label']} · ${money(x['amt'])}'),
                  subtitle: Text(fd(x['d'])),
                  trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () async {
                    if (await askYes(c, 'Supprimer cette dépense ?')) act('Dépense supprimée', () => S.L('x').removeWhere((q) => q['id'] == x['id']));
                  })),
          ])));
}

class RelPage extends StatelessWidget {
  final String? cid;
  const RelPage({super.key, this.cid});
  @override
  Widget build(BuildContext c) {
    final l = lateList().where((x) => cid == null || x['c']['id'] == cid).toList();
    return Scaffold(
        appBar: AppBar(title: Text('Relances (${l.length})'), actions: [IconButton(icon: const Icon(Icons.download), tooltip: 'Extraire les listes', onPressed: () => statusExport(c, cid))]),
        body: l.isEmpty
            ? const Center(child: Text("Personne n'est en retard."))
            : ListView(padding: const EdgeInsets.all(16), children: [
                for (final x in l)
                  Card(
                      child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(x['m']['name'], style: const TextStyle(fontWeight: FontWeight.bold)),
                            Text('${x['c']['label']} · reste ${money(x['due'])}'),
                            const SizedBox(height: 6),
                            if (((x['m']['tel'] ?? '') as String).isEmpty)
                              const Text('Pas de numéro enregistré')
                            else
                              Wrap(spacing: 8, children: () {
                                final tel = (x['m']['tel'] as String);
                                final text = Uri.encodeComponent("Bonjour ${x['m']['name']}, rappel pour « ${x['c']['label']} » : il reste ${money(x['due'])} à verser. Merci. ${S.a['name']}");
                                return [
                                  FilledButton.tonal(onPressed: () => launch_('https://wa.me/${tel.replaceAll(RegExp(r'[^0-9]'), '')}?text=$text'), child: const Text('WhatsApp')),
                                  FilledButton.tonal(onPressed: () => launch_('sms:${tel.replaceAll(RegExp(r'[^0-9+]'), '')}?body=$text'), child: const Text('SMS')),
                                ];
                              }()),
                          ]))),
              ]));
  }
}
