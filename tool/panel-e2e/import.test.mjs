// Unit tests of the student file reader, taken straight from the page's own script.
import fs from 'node:fs';
import assert from 'node:assert/strict';
import {test} from 'node:test';

const src = fs.readFileSync(new URL('../../docs/admin/index.html', import.meta.url), 'utf8');
const cut = (a, b) => src.slice(src.indexOf(a), src.indexOf(b, src.indexOf(a)));
const code = cut('function parseCsv(text){', 'function importDialog(){');
const {readStudents} = new Function(code + '; return {readStudents};')();
const enc = t => new TextEncoder().encode(t).buffer;
const utf16 = t => { const b = new Uint8Array(2 + t.length*2); b[0]=0xFF; b[1]=0xFE; for (let i=0;i<t.length;i++){ const c=t.charCodeAt(i); b[2+i*2]=c&255; b[3+i*2]=c>>8; } return b.buffer; };
test('plain four columns, no header (as before)', () => {
  const r = readStudents(enc('2120001,أحمد علي,كلية الهندسة,a@hu.edu.jo\n2120002,سارة,كلية الطب,\n'));
  assert.deepEqual(r.bad, []); assert.equal(r.data.length, 2);
  assert.deepEqual(r.data[0], {number:'2120001', name:'أحمد علي', faculty:'كلية الهندسة', email:'a@hu.edu.jo'});
});
test('english header in the old order (as before)', () => {
  const r = readStudents(enc('number,name,faculty,email\n2120001,Ahmad,Eng,a@hu.edu.jo\n'));
  assert.deepEqual(r.bad, []); assert.equal(r.data.length, 1); assert.equal(r.data[0].name, 'Ahmad');
});
test('registrar export: serial column, seven columns, arabic headers, any order', () => {
  const r = readStudents(enc('م,الاسم,الرقم الجامعي,الكلية,التخصص,المستوى,البريد الإلكتروني\n1,ليث الحوراني,٢١٢٠٠٠١,كلية الآداب,لغة عربية,3,L@hu.edu.jo\n2,منى,2120002,كلية العلوم,فيزياء,2,\n'));
  assert.deepEqual(r.bad, []); assert.equal(r.named, true);
  assert.deepEqual(r.data[0], {number:'2120001', name:'ليث الحوراني', faculty:'كلية الآداب', email:'l@hu.edu.jo'});
  assert.equal(r.data[1].email, '');
});
test('empty trailing cells from Excel are ignored', () => {
  const r = readStudents(enc('2120001,أحمد,هندسة,a@hu.edu.jo,,,\n2120002,سارة,طب,,,,\n'));
  assert.deepEqual(r.bad, []); assert.equal(r.data.length, 2);
});
test('semicolons and UTF-16 tab text', () => {
  assert.equal(readStudents(enc('الرقم;الاسم\n2120001;أحمد\n')).data[0].name, 'أحمد');
  const r = readStudents(utf16('الرقم الجامعي\tالاسم\tالكلية\n2120001\tأحمد علي\tهندسة\n'));
  assert.deepEqual(r.bad, []); assert.deepEqual(r.data[0], {number:'2120001', name:'أحمد علي', faculty:'هندسة', email:''});
});
test('header without a number or name column falls back to position and is refused if wrong', () => {
  const r = readStudents(enc('الاسم الأول,اسم العائلة\nأحمد,علي\n'));
  assert.equal(r.data.length, 0); assert.equal(r.bad.length, 1);
});
test('still strict: bad number, missing name, duplicate, bad email, six real columns without header', () => {
  const r = readStudents(enc('2120001,أحمد,هندسة,a@hu.edu.jo\nxx yy,سارة,طب,\n2120003,,طب,\n2120001,مكرر,طب,\n2120004,منى,طب,not-an-email\n2120005,ا,ب,c@d.e,x,y\n'));
  assert.equal(r.data.length, 1); assert.equal(r.bad.length, 5);
  assert.match(r.bad[0], /سطر 2: رقم غلط/); assert.match(r.bad[1], /بدون اسم/); assert.match(r.bad[2], /رقم مكرر/); assert.match(r.bad[3], /بريد غلط/); assert.match(r.bad[4], /أعمدة زيادة/);
});
test('unbalanced quote refuses the file', () => { assert.equal(readStudents(enc('2120001,"أحمد,هندسة\n')).data.length, 0); });
