# Pi's colours from the shared palette: neon cyan for what is active, amber
# for headings and warnings, and no filled panels.
{ colors, accent, ... }:
let
  # Tertiary text: darker than `muted`, still readable on the background.
  faint = "#5C8593";
in {
  name = "holo";
  appearance = "dark";

  colors = {
    accent = accent.primary;
    border = accent.line;
    borderAccent = accent.primary;
    borderMuted = accent.dim;
    success = colors.bright.green;
    error = accent.hot;
    warning = accent.warm;
    muted = accent.muted;
    dim = faint;
    text = colors.foreground;
    thinkingText = accent.muted;

    selectedBg = accent.panel;
    scrollbarTrack = accent.dim;
    scrollbarThumb = accent.line;
    searchMatchBg = "#3B301E"; # background with a quarter of amber
    searchMatchText = accent.warm;

    # Flat: panels keep the terminal's background and get a line box instead
    # (frames.ts and task-tree.ts draw them).
    userMessageBg = "";
    userMessageText = accent.textBright;
    customMessageBg = "";
    customMessageText = accent.muted;
    customMessageLabel = colors.bright.magenta;
    toolPendingBg = "";
    toolSuccessBg = "";
    toolErrorBg = "";
    toolTitle = accent.textBright;
    toolOutput = accent.muted;

    mdHeading = accent.warm;
    mdLink = accent.secondary;
    mdLinkUrl = accent.muted;
    mdCode = accent.primary;
    mdCodeBlock = accent.textDim;
    mdCodeBlockBorder = accent.line;
    mdQuote = accent.muted;
    mdQuoteBorder = accent.line;
    mdHr = accent.line;
    mdListBullet = accent.primary;

    toolDiffAdded = colors.bright.green;
    toolDiffRemoved = accent.hot;
    toolDiffContext = accent.muted;

    syntaxComment = faint;
    syntaxKeyword = accent.secondary;
    syntaxFunction = accent.warm;
    syntaxVariable = colors.foreground;
    syntaxString = colors.normal.green;
    syntaxNumber = colors.bright.magenta;
    syntaxType = accent.primary;
    syntaxOperator = accent.muted;
    syntaxPunctuation = accent.muted;

    # The editor border: from an unlit rim up to the neon accent at high,
    # then into the warm colours for the levels beyond it.
    thinkingOff = accent.dim;
    thinkingMinimal = accent.line;
    thinkingLow = colors.normal.blue;
    thinkingMedium = colors.normal.cyan;
    thinkingHigh = accent.primary;
    thinkingXhigh = accent.warm;
    thinkingMax = accent.hot;

    bashMode = colors.bright.green;
  };

  export = {
    pageBg = colors.background;
    cardBg = accent.surface;
    infoBg = accent.panel;
  };
}
