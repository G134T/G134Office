# G134Office: independent editor modules

The Full desktop app currently uses a text-document engine and a separate PDF workspace.
Spreadsheets and presentations require their own data models and views; opening those
files as raw text is not supported. The following is proposed work, not a feature claim.

| Module | First usable milestone | Fidelity and safety tests |
|---|---|---|
| Spreadsheets | Native grid, sheet tabs, selection, editing cells, formulas (including references), undo/redo, opening XLS/XLSX via Apache POI, genuine XLSX export | Reopen workbook after edits; check formulas, styles, dates, merged cells and multi-sheet references; report unsupported parts before saving |
| Presentations | Slide navigator, slide canvas, text boxes, images, slide layouts, reorder, presentation mode, opening PPT/PPTX via Apache POI, genuine PPTX export | Reopen slides after edits; check positions, text, colors, aspect ratios and embedded images; preserve or report unsupported objects |
| Shared document shell | Route files by type, independent editor state, open/save/Save As, recent files, theme, zoom, keyboard shortcuts, safe Windows associations | Register only supported extensions once the corresponding workspace passes tests; verify real Windows double-click and files with Unicode paths |

Do not overwrite legacy or macro-enabled source files with a lossy modern-format
export. Keep original files intact and request a different destination when necessary.
Prioritize editing and data integrity over adding format names to the file picker.
