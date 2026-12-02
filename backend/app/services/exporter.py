import csv
import io

from openpyxl import Workbook
from openpyxl.styles import Font
from reportlab.lib import colors
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import getSampleStyleSheet
from reportlab.platypus import Paragraph, SimpleDocTemplate, Spacer, Table, TableStyle

from ..utils.validation import inr


def _safe(v):
    # Prevent CSV/Excel formula injection from user-entered text.
    return f"'{v}" if isinstance(v, str) and v[:1] in ("=", "+", "-", "@") else v


def to_csv(r) -> bytes:
    buf = io.StringIO()
    w = csv.writer(buf)
    w.writerow([r["title"]]); w.writerow([r["subtitle"]]); w.writerow([])
    for s in r["summary"]:
        w.writerow([s["label"], s["value"]])
    for t in r["tables"]:
        w.writerow([]); w.writerow([t["title"]]); w.writerow([c["label"] for c in t["columns"]])
        for row in t["rows"]:
            w.writerow([_safe(row.get(c["key"], "")) for c in t["columns"]])
    return ("﻿" + buf.getvalue()).encode("utf-8")


def to_excel(r) -> bytes:
    wb = Workbook()
    ws = wb.active
    ws.title = "Summary"
    ws.append([r["title"]]); ws["A1"].font = Font(bold=True, size=14)
    ws.append([r["subtitle"]]); ws.append([])
    for s in r["summary"]:
        ws.append([s["label"], s["value"]])
    ws.column_dimensions["A"].width = 32
    for t in r["tables"]:
        sh = wb.create_sheet(t["title"][:31])
        sh.append([c["label"] for c in t["columns"]])
        for cell in sh[1]:
            cell.font = Font(bold=True)
        for row in t["rows"]:
            sh.append([_safe(row.get(c["key"])) for c in t["columns"]])
        for i, c in enumerate(t["columns"], start=1):
            sh.column_dimensions[chr(64 + i)].width = max(12, len(c["label"]) + 4)
            if c["money"]:
                for cell in list(sh.iter_cols(min_col=i, max_col=i, min_row=2))[0] if sh.max_row > 1 else []:
                    cell.number_format = '"₹"#,##0.00'
    out = io.BytesIO()
    wb.save(out)
    return out.getvalue()


def to_pdf(r) -> bytes:
    out = io.BytesIO()
    doc = SimpleDocTemplate(out, pagesize=A4, leftMargin=36, rightMargin=36, topMargin=36, bottomMargin=36)
    st = getSampleStyleSheet()
    # Standard PDF fonts lack the ₹ glyph, so PDFs use "Rs.".
    txt = lambda v: str(v if v is not None else "").replace("₹", "Rs.")
    els = [Paragraph(r["title"], st["Title"]), Paragraph(r["subtitle"], st["Normal"]), Spacer(1, 10)]
    els.append(Table([[s["label"], txt(s["value"])] for s in r["summary"]], hAlign="LEFT"))
    for t in r["tables"]:
        els += [Spacer(1, 14), Paragraph(t["title"], st["Heading3"])]
        data = [[c["label"] for c in t["columns"]]]
        data += [[txt(inr(row.get(c["key"]))) if c["money"] else txt(row.get(c["key"])) for c in t["columns"]] for row in t["rows"]] or [["No records"]]
        tbl = Table(data, repeatRows=1, hAlign="LEFT")
        tbl.setStyle(TableStyle([("FONTNAME", (0, 0), (-1, 0), "Helvetica-Bold"), ("FONTSIZE", (0, 0), (-1, -1), 8),
                                 ("BACKGROUND", (0, 0), (-1, 0), colors.HexColor("#f1f5f9")),
                                 ("LINEBELOW", (0, 0), (-1, -1), 0.25, colors.HexColor("#e2e8f0"))]))
        els.append(tbl)
    doc.build(els)
    return out.getvalue()
