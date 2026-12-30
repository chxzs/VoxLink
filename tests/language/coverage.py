from pathlib import Path
import re
catalog=Path("Language.swift").read_text()
keys=set(re.findall(r'^    "([^"]+)":\(',catalog,re.M))
missing=set()
for path in Path('.').glob('*.swift'):
    if path.name=='Language.swift':continue
    for text in re.findall(r'"([^"\n]*[一-龥][^"\n]*)"',path.read_text()):
        if text not in keys:missing.add((str(path),text))
assert not missing,missing
print('PASS source coverage')
