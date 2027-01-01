import assert from 'node:assert/strict';
import test from 'node:test';
import { readableLines } from './ocr.mjs';
import { languageOf } from './translate.mjs';

test('chooses the translation direction from letters, not numbers or punctuation', () => {
  assert.equal(languageOf('Москва, 10:30. Вход A.'), 'ru');
  assert.equal(languageOf('Welcome to Moscow! (Москва)'), 'en');
  assert.equal(languageOf('Ёж'), 'ru');
});

test('keeps complete OCR lines but skips unreliable fragments on textured backgrounds', () => {
  const word = (block, score, text) => `5\t1\t${block}\t1\t1\t1\t0\t0\t50\t20\t${score}\t${text}`;
  const data = [
    word(1, 97, 'Музей'), word(1, 27, 'открыт'), word(1, 93, 'сегодня.'),
    word(2, 59, 'а'), word(3, 74, '~~'), word(4, 32, 'XYZ'),
    word(5, 93, '10'), word(5, 92, 'am'),
  ];
  assert.equal(readableLines(data.join('\n')), 'Музей открыт сегодня.\n10 am');
  assert.equal(readableLines(''), '');
});
