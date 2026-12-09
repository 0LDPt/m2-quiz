import json, os, re, sys

BASE = os.path.dirname(os.path.abspath(__file__))

_NUM = re.compile(r'^(?:[（(]?\d+[)）.、]|\d+\s*[.)]|[-—•·]|▶)')


def norm_text(s):
    """把抓取时留下的硬换行整理成段落：不以序号开头的行并回上一行。"""
    s = (s or '').replace('\r', '').replace('\u3000', ' ')
    lines = [l.strip() for l in s.split('\n')]
    lines = [l for l in lines if l]
    out = []
    for l in lines:
        if not out or _NUM.match(l) or re.match(r'^【', l) or l.startswith('使用深度') or l.startswith('难度') or l.startswith('来源'):
            out.append(l)
        else:
            prev = out[-1]
            joiner = '' if prev and prev[-1] in '，。；：、（）()' else ''
            out[-1] = prev + joiner + l
    txt = '\n'.join(out)
    txt = re.sub(r'\n{2,}', '\n', txt)
    txt = re.sub(r'["“”\s]+$', '', txt)
    txt = txt.replace('】""', '】').replace('）""', '）')
    return txt.strip()

def load_jsonl(name):
    out = {}
    p = os.path.join(BASE, name)
    if not os.path.exists(p):
        return out
    with open(p, 'r', encoding='utf-8') as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            try:
                rec = json.loads(line)
            except Exception:
                continue
            out[int(rec['n'])] = rec
    return out

def main():
    qs = load_jsonl('questions.jsonl')
    total = len(qs)
    missing = [n for n in range(1, (max(qs) if qs else 0) + 1) if n not in qs]
    data = []
    with_ans = 0
    for n in sorted(qs):
        rec = qs[n]
        opts = []
        raw = rec.get('options') or []
        for i in range(0, len(raw) - 1, 2):
            opts.append(raw[i + 1])
        item = {
            'n': n,
            'q': norm_text(rec.get('q') or ''),
            'o': opts,
            'a': (rec.get('answer') or '').strip(),
            'x': norm_text(rec.get('analysis') or ''),
        }
        if item['a']:
            with_ans += 1
        data.append(item)

    payload = json.dumps(data, ensure_ascii=False, separators=(',', ':'))
    tpl = open(os.path.join(BASE, 'template.html'), 'r', encoding='utf-8').read()
    out = tpl.replace('__DATA__', payload).replace('__TOTAL__', str(total))
    with open(os.path.join(BASE, '刷题.html'), 'w', encoding='utf-8') as f:
        f.write(out)
    import shutil
    shutil.copyfile(os.path.join(BASE, '刷题.html'), os.path.join(BASE, 'quiz.html'))
    print('TOTAL', total, 'WITH_ANS', with_ans, 'MISSING', len(missing), 'SIZE', len(out))
    if missing:
        print('MISSING_LIST', ','.join(str(x) for x in missing[:50]))

if __name__ == '__main__':
    main()
