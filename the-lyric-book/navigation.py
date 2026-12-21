import re


def target(kind, number):
    return kind + '-' + number.replace('.', '-')


def navigate(text, pages=None):
    def lookup(label, key):
        if pages is not None:
            label += f' (p. {pages[key]})'
        return f'[{label}](#{key})'

    solutions = dict(re.findall(r'^## (F\.\d+) Exercise (\d+\.\d+) ', text, re.M))
    answers = {v:k for k,v in solutions.items()}
    chapters = {name: target('chapter', str(i)) for i,name in enumerate(re.findall(r'^# (.+)$',text,re.M))}
    sections = set(re.findall(r'^## (\w+\.\d+) ',text,re.M))
    index = contents = False
    def reference(m):
        n = m[0]
        if exercise_index and n in answers:
            return lookup(n, target('exercise', n))
        return lookup(n, target('section', n)) if n in sections else n
    lines = []
    code = False
    for line in text.splitlines(keepends=True):
        if line.startswith('```'):
            code = not code
        if not code and line.startswith('# '):
            name = line[2:].strip()
            index = name == 'Index'
            contents = False
            line = f'# [{name}]{{#{chapters[name]}}}\n'
        elif line.startswith('## Contents'):
            contents = True
        elif contents and line.startswith('- '):
            name = line[2:].strip()
            line = '- ' + lookup(name, chapters[name]) + '\n'
        elif index and not code:
            exercise_index = line.startswith("- **Exercise solutions**")
            parts = re.split(r'(`[^`]*`)',line)
            for i in range(0,len(parts),2):
                parts[i] = re.sub(r'\b(?:\d+|[A-F])\.\d+\b',reference,parts[i])
            line = ''.join(parts)
        elif not code and (m := re.match(r'^## (\w+\.\d+) ', line)):
            n = m[1]
            line = line.replace(n, f'[{n}]{{#{target("section", n)}}}', 1)
            if n in solutions:
                ex = solutions[n]
                line += f'\n[Back to Exercise {ex}](#{target("exercise",ex)})\n'
        elif not code and (m := re.match(r'^\*\*(\d+\.\d+)\*\* ', line)):
            n = m[1]
            line = line.replace(m[0], f'[**{n}**]{{#{target("exercise",n)}}} ', 1)
            if n in answers:
                line = line.rstrip('\n') + f' [Solution](#{target("section",answers[n])})\n'
        if not code and not line.startswith('```'):
            if index:
                line = re.sub(r'`(LY[CR]\d{3})`', r'[`\1`]{#diagnostic-\1}', line)
            else:
                line = re.sub(r'`(LY[CR]\d{3})`', r'[`\1`](#diagnostic-\1)', line)
                line = re.sub(r'§((?:\d+|[A-F])\.\d+)\b',
                              lambda m: f'[{m[0]}](#{target("section", m[1])})', line)
        lines.append(line)
    return ''.join(lines)
