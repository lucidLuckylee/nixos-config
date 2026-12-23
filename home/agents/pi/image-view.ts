// A click on an image in the transcript enlarges it in place, as wide as the
// terminal or as tall as fits on the screen, and a second click makes it
// small again. A right click opens it full screen in imv, which zooms with
// the scroll wheel (two fingers on a touchpad) and Ctrl+plus and minus, and
// pans by dragging; Escape or q closes it. Pi's images take no clicks, so the
// tool row that shows them gets a mouse handler of its own.
import { spawn } from "node:child_process";
import { createHash } from "node:crypto";
import { mkdirSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { type ExtensionAPI, ToolExecutionComponent } from "@earendil-works/pi-coding-agent";
import { getCellDimensions, type TuiMouseEvent } from "@earendil-works/pi-tui";

// The width a row's images had before they were enlarged.
const small = new WeakMap<object, number>();
const original = Symbol.for("holo.image-view.handleMouse");

function open(data: string, mimeType: string) {
	const dir = join(process.env.XDG_RUNTIME_DIR ?? tmpdir(), "pi-images");
	mkdirSync(dir, { recursive: true, mode: 0o700 });
	const name = createHash("sha1").update(data).digest("hex").slice(0, 16);
	const file = join(dir, `${name}.${mimeType.split("/")[1] ?? "png"}`);
	writeFileSync(file, Buffer.from(data, "base64"));
	spawn("imv", ["-f", file], { detached: true, stdio: "ignore" }).unref();
}

export default function (pi: ExtensionAPI) {
	const proto = ToolExecutionComponent.prototype as any;

	pi.on("session_start", (_event, ctx) => {
		if (ctx.mode !== "tui") return;
		proto[original] ??= proto.handleMouse;
		proto.handleMouse = function (event: TuiMouseEvent) {
			// The images are the row's last lines, each below a blank one.
			// Pi makes a click of the left button only.
			if ((event.type === "click" && event.button === "left") || (event.type === "press" && event.button === "right")) {
				let end = event.height;
				for (let i = this.imageComponents.length - 1; i >= 0; i--) {
					const start = end - this.imageComponents[i].render(event.width).length;
					if (event.y >= start && event.y < end) {
						if (event.button === "right") {
							const source = this.imageSources[i];
							open(source.data, source.mimeType);
							return { handled: true, render: false };
						}
						const before = small.get(this);
						if (before !== undefined) {
							small.delete(this);
							this.setImageWidthCells(before);
						} else {
							const cell = getCellDimensions();
							const image = this.imageComponents[i].dimensions;
							const rows = Math.max(1, (process.stdout.rows ?? 40) - 8);
							const fits = Math.floor((rows * cell.heightPx * image.widthPx) / (cell.widthPx * image.heightPx));
							small.set(this, this.imageWidthCells);
							this.setImageWidthCells(Math.max(this.imageWidthCells, Math.min(event.width, fits)));
						}
						return { handled: true };
					}
					end = start - 1;
				}
			}
			return proto[original].call(this, event);
		};
	});

	pi.on("session_shutdown", () => {
		if (proto[original]) proto.handleMouse = proto[original];
	});
}
