function parse(line, index, pins) {
    const parts = line.split('\t');
    const id = parts[0] || "";
    const content = parts.slice(1).join('\t') || line;
    const isImage = content.includes("[[ binary data");
    const hasHtmlImage = !isImage && content.includes("<img");
    const isDirectImageUrl = !isImage && !hasHtmlImage && content.match(/^https?:\/\/.*\.(png|jpg|jpeg|gif|webp|bmp)/i);
    // cliphist previews images as "[[ binary data 310 KiB png 1359x675 ]]"
    // — the format is the extension, not a mime type.
    const mime = isImage ? `image/${content.match(/\[\[\s*binary data.*?\s(png|jpe?g|gif|webp|bmp)/i)?.[1]?.toLowerCase() ?? "png"}` : "";

    return {
        id: id,
        content: content,
        preview: isImage ? `${mime.replace("image/", "")} image` : content.substring(0, 100),
        mime: mime,
        isPinned: pins.includes(id),
        isImage: isImage,
        imageUrl: isDirectImageUrl ? content.trim() : "",
        hasImageUrl: hasHtmlImage || !!isDirectImageUrl,
        needsDecodeForUrl: hasHtmlImage,
        index: index
    };
}

function inCategory(item, category) {
    return category === "images" ? item.isImage : category === "misc" ? !item.isImage : category === "all";
}

function visibleItems(history, category, query) {
    const needle = query.toLowerCase();
    return history.filter(item => inCategory(item, category) && item.content.toLowerCase().includes(needle))
        .sort((a, b) => Number(b.isPinned) - Number(a.isPinned) || a.index - b.index);
}

function newestIndex(items) {
    return items.reduce((best, item, index) => best < 0 || item.index < items[best].index ? index : best, -1);
}

function deletable(history, category) {
    return history.filter(item => !item.isPinned && inCategory(item, category));
}

function remoteImage(url) {
    return /^https?:\/\/[^\s]+$/i.test(url);
}
