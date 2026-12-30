/// The public legal texts and the small Markdown subset they are written in.
///
/// `assets/legal/*.md` is the only source. The app renders it natively and
/// `tool/build_legal_pages.dart` turns it into the public web pages, so the
/// two can never say different things.
library;

/// Whether the texts were approved for the public. It stays false until legal
/// review ends; production builds refuse to ship while it is.
const legalTextsApproved = false;

const legalDraftNotice =
    'Rascunho em revisão. Este texto ainda não foi aprovado e não está em '
    'vigor.';

enum LegalDocument {
  terms('termos', 'Termos de Uso'),
  privacy('privacidade', 'Política de Privacidade'),
  accountDeletion('excluir-conta', 'Excluir a conta');

  const LegalDocument(this.slug, this.title);

  /// File name of the source and path of the public page.
  final String slug;
  final String title;

  String get asset => 'assets/legal/$slug.md';
}

/// A run of text. [pending] marks a `[blank]` someone still has to fill in.
class LegalSpan {
  const LegalSpan(this.text, {this.bold = false, this.pending = false});

  final String text;
  final bool bold;
  final bool pending;
}

typedef LegalText = List<LegalSpan>;

sealed class LegalBlock {
  const LegalBlock();
}

class LegalHeading extends LegalBlock {
  const LegalHeading(this.level, this.text);
  final int level;
  final LegalText text;
}

class LegalParagraph extends LegalBlock {
  const LegalParagraph(this.text);
  final LegalText text;
}

class LegalQuote extends LegalBlock {
  const LegalQuote(this.text);
  final LegalText text;
}

class LegalList extends LegalBlock {
  const LegalList(this.items);
  final List<LegalText> items;
}

class LegalTable extends LegalBlock {
  const LegalTable(this.header, this.rows);
  final List<LegalText> header;
  final List<List<LegalText>> rows;
}

final _heading = RegExp(r'^(#{1,3}) (.+)$');
final _inline = RegExp(r'\*\*(.+?)\*\*|\[[^\]]+\]');

/// Parses the subset; anything else fails loudly instead of reaching a parent
/// as stray Markdown.
List<LegalBlock> parseLegalMarkdown(String source) {
  final blocks = <LegalBlock>[];
  for (final chunk in source.trim().split(RegExp(r'\r?\n\s*\n'))) {
    final lines = chunk.split(RegExp(r'\r?\n')).map((l) => l.trim()).toList();
    final heading = _heading.firstMatch(lines.first);
    if (heading != null && lines.length == 1) {
      blocks.add(
        LegalHeading(heading.group(1)!.length, _spans(heading.group(2)!)),
      );
    } else if (lines.every((line) => line.startsWith('- '))) {
      blocks.add(
        LegalList([for (final line in lines) _spans(line.substring(2))]),
      );
    } else if (lines.every((line) => line.startsWith('> '))) {
      blocks.add(
        LegalQuote(_spans(lines.map((l) => l.substring(2)).join(' '))),
      );
    } else if (lines.every((line) => line.startsWith('|'))) {
      blocks.add(_table(lines));
    } else if (lines.length == 1 && !RegExp('^([#>|]|- )').hasMatch(chunk)) {
      blocks.add(LegalParagraph(_spans(lines.single)));
    } else {
      throw FormatException('Trecho não suportado no texto legal: "$chunk"');
    }
  }
  return blocks;
}

LegalTable _table(List<String> lines) {
  List<LegalText> cells(String line) => [
    for (final cell in line.substring(1, line.length - 1).split('|'))
      _spans(cell.trim()),
  ];
  if (lines.length < 3 || !RegExp(r'^[|\s-]+$').hasMatch(lines[1])) {
    throw FormatException('Tabela inválida no texto legal: "${lines.first}"');
  }
  final header = cells(lines.first);
  final rows = [for (final line in lines.skip(2)) cells(line)];
  if (rows.any((row) => row.length != header.length)) {
    throw FormatException('Tabela com colunas a mais: "${lines.first}"');
  }
  return LegalTable(header, rows);
}

LegalText _spans(String source) {
  final spans = <LegalSpan>[];
  var end = 0;
  for (final match in _inline.allMatches(source)) {
    if (match.start > end) {
      spans.add(LegalSpan(source.substring(end, match.start)));
    }
    final bold = match.group(1);
    spans.add(
      bold == null
          ? LegalSpan(match.group(0)!, pending: true)
          : LegalSpan(bold, bold: true),
    );
    end = match.end;
  }
  if (end < source.length) spans.add(LegalSpan(source.substring(end)));
  return spans;
}
