function layout(sections, columns) {
    const rows = [];
    const flat = [];
    const rowOf = [];
    const starts = {};

    for (const s of sections) {
        if (s.items.length === 0)
            continue;

        starts[s.id] = rows.length;
        if (s.title)
            rows.push({
                kind: "header",
                group: s.id,
                title: s.title
            });

        for (let i = 0; i < s.items.length; i += columns) {
            const row = {
                kind: "row",
                group: s.id,
                start: flat.length,
                items: s.items.slice(i, i + columns)
            };
            for (let j = 0; j < row.items.length; j++)
                rowOf.push(rows.length);
            rows.push(row);
            flat.push(...row.items);
        }
    }

    return {
        rows,
        flat,
        rowOf,
        starts
    };
}
