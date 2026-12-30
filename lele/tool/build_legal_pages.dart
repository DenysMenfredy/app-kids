import 'dart:convert';
import 'dart:io';

import 'package:lele/features/legal/domain/legal_document.dart';

/// Builds the public legal pages in `web/` from `assets/legal/*.md`.
///
///   dart tool/build_legal_pages.dart                  # writes the pages
///   dart tool/build_legal_pages.dart --require-approved
///
/// The second form writes nothing and fails while the texts are a draft or
/// still have blanks; the production workflows run it before building.
void main(List<String> args) {
  if (args.contains('--require-approved')) {
    final problems = legalReleaseProblems();
    if (problems.isEmpty) return;
    for (final problem in problems) {
      stderr.writeln('::error::$problem');
    }
    exitCode = 1;
    return;
  }
  for (final document in LegalDocument.values) {
    legalPageFile(document)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(legalPageHtml(document));
  }
}

/// `web/termos/index.html` is served at `/termos/` by Hosting, ahead of the
/// app's catch-all rewrite.
File legalPageFile(LegalDocument document) =>
    File('web/${document.slug}/index.html');

List<String> legalReleaseProblems() => [
  if (!legalTextsApproved)
    'Os textos legais ainda são rascunho (legalTextsApproved = false).',
  for (final document in LegalDocument.values)
    if (_source(document).contains('['))
      '${document.asset} ainda tem campos em [colchetes] por preencher.',
];

String _source(LegalDocument document) =>
    File(document.asset).readAsStringSync();

String legalPageHtml(LegalDocument document) {
  const draft = legalTextsApproved
      ? ''
      : '\n    <p class="legal-draft" role="note">$legalDraftNotice</p>';
  final links = [
    for (final other in LegalDocument.values)
      if (other != document) '<a href="/${other.slug}/">${other.title}</a>',
  ].join('\n      ');
  final body = parseLegalMarkdown(
    _source(document),
  ).map(_block).join('\n').replaceAll('\n', '\n    ');
  return '''
<!DOCTYPE html>
<!-- Gerado de ${document.asset} por tool/build_legal_pages.dart. Não edite. -->
<html lang="pt-BR">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="theme-color" content="#FF7A45">${legalTextsApproved ? '' : '\n  <meta name="robots" content="noindex">'}
  <title>${document.title} — Letrando</title>
  <link rel="icon" type="image/png" href="/favicon.png">
  <link rel="stylesheet" href="/legal.css">
</head>
<body>
  <header class="legal-header"><a href="/">Letrando</a></header>
  <main class="legal-main">$draft
    $body
  </main>
  <footer class="legal-footer">
    <nav aria-label="Outras páginas">
      <a href="/">Abrir o Letrando</a>
      $links
    </nav>
  </footer>
</body>
</html>
''';
}

String _block(LegalBlock block) => switch (block) {
  LegalHeading(:final level, :final text) =>
    '<h$level>${_text(text)}</h$level>',
  LegalParagraph(:final text) => '<p>${_text(text)}</p>',
  LegalQuote(:final text) => '<blockquote>${_text(text)}</blockquote>',
  LegalList(:final items) =>
    '<ul>\n${items.map((i) => '  <li>${_text(i)}</li>').join('\n')}\n</ul>',
  LegalTable(:final header, :final rows) =>
    '<div class="legal-table" tabindex="0" role="region" '
        'aria-label="Tabela: ${_plain(header.first)}">\n<table>\n'
        '  <thead><tr>${header.map((c) => '<th scope="col">${_text(c)}</th>').join()}</tr></thead>\n'
        '  <tbody>\n'
        '${rows.map((r) => '    <tr>${_cells(header, r)}</tr>').join('\n')}\n'
        '  </tbody>\n</table>\n</div>',
};

/// On a phone the header row is hidden, so each cell carries its column name.
String _cells(List<LegalText> header, List<LegalText> row) => [
  '<td>${_text(row.first)}</td>',
  for (var i = 1; i < row.length; i++)
    '<td data-label="${_plain(header[i])}">${_text(row[i])}</td>',
].join();

String _plain(LegalText text) =>
    htmlEscape.convert(text.map((span) => span.text).join());

String _text(LegalText text) => text.map((span) {
  final escaped = const HtmlEscape(HtmlEscapeMode.element).convert(span.text);
  if (span.pending) return '<mark>$escaped</mark>';
  return span.bold ? '<strong>$escaped</strong>' : escaped;
}).join();
