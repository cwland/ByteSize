import { afterEach, describe, expect, it } from "vitest";
import { cleanup, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import MyFoodsPage from "./MyFoodsPage";
import { fakeServer } from "../../test/fakeServer";
import { renderWithSession } from "../../test/renderWithSession";
import { breakfastMeal, chili, chiliDetail, shake } from "../../test/myFoodsFixtures";

const listPaths = (server: ReturnType<typeof fakeServer>) => server.sent.filter((s) => s.method === "GET" && s.path.startsWith("/api/my-foods?")).map((s) => s.path);

function show(routes: Record<string, (b: any, path: string) => unknown> = {}) {
  const server = fakeServer({
    "GET /api/my-foods": () => ({ foods: [chili, breakfastMeal, shake] }),
    ...routes,
  });
  renderWithSession(<MyFoodsPage />);
  return server;
}

afterEach(() => {
  window.location.hash = "";
  localStorage.clear();
});

describe("My Foods", () => {
  it("lists every kind with Recipe and Meal tags; one request serves the type pills, sort and search", async () => {
    const server = show();
    expect(screen.getByRole("heading", { level: 1, name: "My Foods" })).toBeInTheDocument();
    const list = await screen.findByRole("list", { name: "My foods" });
    const rows = within(list).getAllByRole("listitem");
    expect(rows.map((r) => within(r).getAllByRole("button")[0].textContent)).toEqual([
      expect.stringMatching(/Chili.*Recipe/),
      expect.stringMatching(/Usual breakfast.*Meal/),
      expect.stringMatching(/Peanut protein shake/),
    ]);
    // A plain food has no tag
    expect(within(rows[2]).queryByText("Recipe")).toBeNull();
    expect(within(rows[2]).queryByText("Meal")).toBeNull();
    expect(listPaths(server)).toEqual(["/api/my-foods?kind=all&sort=recent"]);

    const user = userEvent.setup();
    // The type pills only filter what was fetched; they don't ask the server again
    await user.click(screen.getByRole("button", { name: /^Recipes/ }));
    expect(within(screen.getByRole("list", { name: "My foods" })).getAllByRole("listitem")).toHaveLength(1);
    await user.selectOptions(screen.getByRole("combobox", { name: "Sort" }), "Most used");
    await waitFor(() => expect(listPaths(server).at(-1)).toBe("/api/my-foods?kind=all&sort=used"));
    await user.selectOptions(screen.getByRole("combobox", { name: "Sort" }), "A–Z");
    await waitFor(() => expect(listPaths(server).at(-1)).toBe("/api/my-foods?kind=all&sort=az"));
    await user.type(screen.getByRole("searchbox", { name: "Search my foods" }), "chi");
    await waitFor(() => expect(listPaths(server).at(-1)).toBe("/api/my-foods?kind=all&sort=az&q=chi"));
  });

  it("the Favorites filter shows every starred food A–Z, database foods too; the star takes one off", async () => {
    const prunes = { ...shake, kind: "cache", id: 42, name: "Prunes", source: "usda" };
    let favs: object[] = [prunes, chili];
    const server = show({
      "GET /api/foods/favorites": () => ({ foods: favs }),
      "DELETE /api/foods/favorites/:kind/:id": () => ((favs = [chili]), { refs: [] }),
    });
    const user = userEvent.setup();
    await user.click(await screen.findByRole("button", { name: "Favorites 2" }));
    const list = screen.getByRole("list", { name: "My foods" });
    expect(within(list).getAllByRole("listitem").map((r) => within(r).getByRole("button", { name: /from favorites$/ }).getAttribute("aria-label"))).toEqual(["Remove Chili from favorites", "Remove Prunes from favorites"]);
    expect(within(list).queryByRole("button", { name: "Delete Prunes" })).not.toBeInTheDocument(); // not theirs to delete
    expect(screen.queryByRole("combobox", { name: "Sort" })).not.toBeInTheDocument(); // always A–Z
    await user.click(within(list).getByRole("button", { name: "Remove Prunes from favorites" }));
    expect(await screen.findByRole("button", { name: "Favorites 1" })).toBeInTheDocument();
    expect(server.writes().map((w) => w.path)).toEqual(["/api/foods/favorites/cache/42"]);
  });

  it("stars one of my foods from the list", async () => {
    const server = show({ "GET /api/foods/favorites": () => ({ foods: [] }), "PUT /api/foods/favorites": () => ({ refs: [] }) });
    await userEvent.setup().click(await screen.findByRole("button", { name: "Add Chili to favorites" }));
    expect(await screen.findByRole("button", { name: "Remove Chili from favorites" })).toBeInTheDocument();
    expect(server.writes()[0].body).toEqual({ food: { kind: "user_food", id: chili.id } });
  });

  it("the Sort dropdown offers Recent, Most used and A–Z", async () => {
    show();
    await screen.findByRole("list", { name: "My foods" });
    const sort = screen.getByRole("combobox", { name: "Sort" });
    expect(within(sort).getAllByRole("option").map((o) => o.textContent)).toEqual(["Recent", "Most used", "A–Z"]);
    expect(sort).toHaveValue("recent");
  });

  it("type pills show counts that follow the search; one is chosen at a time", async () => {
    show({
      "GET /api/my-foods": (_b, path) => {
        const q = new URL(path, "http://x").searchParams.get("q")?.toLowerCase() ?? "";
        return { foods: [chili, breakfastMeal, shake].filter((f) => f.name.toLowerCase().includes(q)) };
      },
    });
    const user = userEvent.setup();
    await screen.findByRole("list", { name: "My foods" });
    const group = screen.getByRole("group", { name: "Show" });
    const names = () => within(group).getAllByRole("button").map((b) => b.textContent);
    expect(names()).toEqual(["All 3", "Favorites 0", "Foods 1", "My edits 1", "Recipes 1", "Meals 1"]);
    expect(screen.getByRole("button", { name: "All 3" })).toHaveAttribute("aria-pressed", "true");

    await user.click(screen.getByRole("button", { name: "Meals 1" }));
    expect(screen.getByRole("button", { name: "Meals 1" })).toHaveAttribute("aria-pressed", "true");
    expect(screen.getByRole("button", { name: "All 3" })).toHaveAttribute("aria-pressed", "false");
    expect(within(screen.getByRole("list", { name: "My foods" })).getAllByRole("listitem")).toHaveLength(1);

    await user.type(screen.getByRole("searchbox", { name: "Search my foods" }), "chi");
    await waitFor(() => expect(names()).toEqual(["All 1", "Favorites 0", "Foods 0", "My edits 0", "Recipes 1", "Meals 0"]));
    expect(screen.getByText("Nothing here matches.")).toBeInTheDocument(); // Meals is still the chosen pill
    await user.click(screen.getByRole("button", { name: "Recipes 1" }));
    expect(within(screen.getByRole("list", { name: "My foods" })).getAllByRole("listitem")).toHaveLength(1);
    expect(screen.getAllByRole("button", { pressed: true })).toHaveLength(1);
  });

  // CR-4 R4.2, as on the iPhone: My edits holds your corrections and the foods you made; Foods only the foods you made
  it("My edits lists corrections and the foods you made; Foods only the foods you made", async () => {
    const fixed = { ...shake, id: 6, name: "Banana (mine)", foodKind: "override" };
    show({ "GET /api/my-foods": () => ({ foods: [chili, breakfastMeal, shake, fixed] }) });
    const user = userEvent.setup();
    await screen.findByRole("list", { name: "My foods" });
    const listed = () => within(screen.getByRole("list", { name: "My foods" })).getAllByRole("listitem").map((li) => li.textContent);
    await user.click(screen.getByRole("button", { name: "Foods 1" }));
    expect(listed()).toHaveLength(1);
    expect(listed()[0]).toContain("Peanut protein shake");
    await user.click(screen.getByRole("button", { name: "My edits 2" }));
    expect(listed()).toHaveLength(2);
    expect(listed().join()).toContain("Banana (mine)");
    expect(listed().join()).toContain("Peanut protein shake");
  });

  it("the search box has a clear button that empties it", async () => {
    const server = show();
    const user = userEvent.setup();
    await screen.findByRole("list", { name: "My foods" });
    const box = screen.getByRole("searchbox", { name: "Search my foods" });
    expect(screen.queryByRole("button", { name: "Clear search" })).toBeNull();
    await user.type(box, "chi");
    await user.click(screen.getByRole("button", { name: "Clear search" }));
    expect(box).toHaveValue("");
    expect(box).toHaveFocus();
    expect(screen.queryByRole("button", { name: "Clear search" })).toBeNull();
    await waitFor(() => expect(listPaths(server).at(-1)).toBe("/api/my-foods?kind=all&sort=recent"));
  });

  it("a search uses the best-match order unless a sort is picked", async () => {
    const server = show();
    const user = userEvent.setup();
    await screen.findByRole("list", { name: "My foods" });
    await user.type(screen.getByRole("searchbox", { name: "Search my foods" }), "chi");
    await waitFor(() => expect(listPaths(server).at(-1)).toBe("/api/my-foods?kind=all&q=chi"));
    expect(screen.getByRole("combobox", { name: "Sort" })).toHaveDisplayValue("Best match");
    await user.selectOptions(screen.getByRole("combobox", { name: "Sort" }), "Most used");
    await waitFor(() => expect(listPaths(server).at(-1)).toBe("/api/my-foods?kind=all&sort=used&q=chi"));
    await user.clear(screen.getByRole("searchbox", { name: "Search my foods" }));
    await waitFor(() => expect(listPaths(server).at(-1)).toBe("/api/my-foods?kind=all&sort=used"));
  });

  it("the type and sort choices are remembered on this device", async () => {
    const first = show();
    const user = userEvent.setup();
    await screen.findByRole("list", { name: "My foods" });
    await user.click(screen.getByRole("button", { name: /^Recipes/ }));
    await user.selectOptions(screen.getByRole("combobox", { name: "Sort" }), "A–Z");
    expect(first.sent.length).toBeGreaterThan(0);
    cleanup();
    show();
    await screen.findByRole("list", { name: "My foods" });
    expect(screen.getByRole("button", { name: /^Recipes/ })).toHaveAttribute("aria-pressed", "true");
    expect(screen.getByRole("combobox", { name: "Sort" })).toHaveValue("az");
  });

  it("junk in the remembered choice is ignored", async () => {
    localStorage.setItem("bytesize.myFoods.1", "{not json");
    show();
    await screen.findByRole("list", { name: "My foods" });
    expect(screen.getByRole("button", { name: /^All/ })).toHaveAttribute("aria-pressed", "true");
    expect(screen.getByRole("combobox", { name: "Sort" })).toHaveValue("recent");
  });

  it("on a narrow phone the controls wrap: pills first, Sort under them on the right", async () => {
    show();
    await screen.findByRole("list", { name: "My foods" });
    const row = screen.getByRole("group", { name: "Show" }).parentElement!;
    expect(row).toHaveClass("flex-wrap");
    expect(screen.getByRole("combobox", { name: "Sort" }).closest("label")).toHaveClass("ml-auto");
  });

  it("New food, New recipe and New quick meal open their editors", async () => {
    show();
    const user = userEvent.setup();
    await screen.findByRole("list", { name: "My foods" });
    await user.click(screen.getByRole("button", { name: "New recipe" }));
    expect(screen.getByRole("heading", { level: 1, name: "New recipe" })).toBeInTheDocument();
    await user.click(screen.getByRole("button", { name: "‹ My Foods" }));
    await user.click(await screen.findByRole("button", { name: "New quick meal" }));
    expect(screen.getByRole("heading", { level: 1, name: "New quick meal" })).toBeInTheDocument();
    await user.click(screen.getByRole("button", { name: "‹ My Foods" }));
    await user.click(await screen.findByRole("button", { name: "New food" }));
    expect(screen.getByRole("heading", { level: 1, name: "New food" })).toBeInTheDocument();
    expect(screen.getByRole("textbox", { name: "Name" })).toHaveValue("");
  });

  describe("New food from a label photo (2026-12-14)", () => {
    const labelDraft = {
      name: "Protein Bar",
      brand: "Acme",
      barcode: null,
      category: "Snacks",
      photoId: "p-1",
      imageUrl: "/api/photos/p-1",
      servings: [{ label: "1 bar", grams: 45 }],
      nutrients: { calories: 190, protein_g: 20, carbs_g: 22, fat_g: 7, fiber_g: 5 },
      aiFields: ["calories", "protein_g", "carbs_g", "fat_g", "fiber_g"],
    };
    const photo = () => new File(["x"], "label.jpg", { type: "image/jpeg" });
    const openNewFood = async (routes: Record<string, (b: any, path: string) => unknown>) => {
      const server = show(routes);
      const user = userEvent.setup();
      await screen.findByRole("list", { name: "My foods" });
      await user.click(screen.getByRole("button", { name: "New food" }));
      return { server, user };
    };

    it("has a Photo button that fills the form from the label", async () => {
      const { user } = await openNewFood({ "POST /api/photos/analyze": () => ({ photoIds: ["p-1"], draft: labelDraft, errors: [], labelReading: true }) });
      expect(screen.getByRole("button", { name: "Photo" })).toBeInTheDocument();
      await user.upload(screen.getByLabelText("Photo file"), photo());
      expect(await screen.findByDisplayValue("Protein Bar")).toBeInTheDocument();
      expect(screen.getByRole("textbox", { name: "Serving size" })).toHaveValue("1 bar");
      expect(screen.getByRole("spinbutton", { name: "Calories" })).toHaveValue(190);
      expect(screen.getByRole("spinbutton", { name: "Protein (g)" })).toHaveValue(20);
      expect(screen.getByRole("spinbutton", { name: "Fiber (g)" })).toHaveValue(5);
    });

    it("keeps a name already typed", async () => {
      const { user } = await openNewFood({ "POST /api/photos/analyze": () => ({ photoIds: ["p-1"], draft: labelDraft, errors: [], labelReading: true }) });
      await user.type(screen.getByRole("textbox", { name: "Name" }), "My bar");
      await user.upload(screen.getByLabelText("Photo file"), photo());
      expect(await screen.findByRole("spinbutton", { name: "Calories" })).toHaveValue(190);
      expect(screen.getByRole("textbox", { name: "Name" })).toHaveValue("My bar");
    });

    it("keeps a typed brand, barcode and nutrients the label doesn't show", async () => {
      const { user } = await openNewFood({ "POST /api/photos/analyze": () => ({ photoIds: ["p-1"], draft: { ...labelDraft, brand: null }, errors: [], labelReading: true }) });
      await user.type(screen.getByRole("textbox", { name: "Brand" }), "Tesco");
      await user.type(screen.getByRole("textbox", { name: "Barcode" }), "5000128331814");
      await user.type(screen.getByRole("spinbutton", { name: "Potassium (mg)" }), "120");
      await user.upload(screen.getByLabelText("Photo file"), photo());
      expect(await screen.findByRole("spinbutton", { name: "Calories" })).toHaveValue(190);
      expect(screen.getByRole("textbox", { name: "Brand" })).toHaveValue("Tesco");
      expect(screen.getByRole("textbox", { name: "Barcode" })).toHaveValue("5000128331814");
      expect(screen.getByRole("spinbutton", { name: "Potassium (mg)" })).toHaveValue(120);
    });

    it("keeps a name typed while the label is being read", async () => {
      let answer: (v: unknown) => void = () => {};
      const { user } = await openNewFood({ "POST /api/photos/analyze": () => new Promise((r) => (answer = r)) });
      await user.upload(screen.getByLabelText("Photo file"), photo());
      await screen.findByText("Reading the label…");
      await user.type(screen.getByRole("textbox", { name: "Name" }), "Mum's crackers");
      answer({ photoIds: ["p-1"], draft: labelDraft, errors: [], labelReading: true });
      await waitFor(() => expect(screen.getByRole("spinbutton", { name: "Calories" })).toHaveValue(190));
      expect(screen.getByRole("textbox", { name: "Name" })).toHaveValue("Mum's crackers");
    });

    it("saves with only a name: a blank serving size is left for the server to call \"1 serving\"", async () => {
      const { server, user } = await openNewFood({ "POST /api/my-foods": (b) => ({ food: { ...shake, id: 98, name: b.name } }) });
      await user.type(screen.getByRole("textbox", { name: "Name" }), "Plain bar");
      await user.clear(screen.getByRole("textbox", { name: "Serving size" }));
      await user.click(screen.getByRole("button", { name: "Save food" }));
      await waitFor(() => expect(server.sent.some((s) => s.method === "POST" && s.path === "/api/my-foods")).toBe(true));
      expect(screen.queryByText("Name the serving size, like “1 cup”")).not.toBeInTheDocument();
    });

    it("a failed read keeps the form and says why", async () => {
      const why = "The AI couldn't read a nutrition label in that photo. Try a clearer photo, or enter the food yourself.";
      const { user } = await openNewFood({ "POST /api/photos/analyze": () => ({ photoIds: ["p-1"], errors: [{ source: "ai", message: why }], labelReading: true }) });
      await user.type(screen.getByRole("textbox", { name: "Name" }), "My bar");
      await user.upload(screen.getByLabelText("Photo file"), photo());
      expect(await screen.findByText(why)).toBeInTheDocument();
      expect(screen.getByRole("textbox", { name: "Name" })).toHaveValue("My bar");
    });

    it("says so when no AI service can read photos", async () => {
      const { user } = await openNewFood({ "POST /api/photos/analyze": () => ({ photoIds: ["p-1"], errors: [], labelReading: false }) });
      await user.upload(screen.getByLabelText("Photo file"), photo());
      expect(await screen.findByText("Add an AI service that reads photos to read labels")).toBeInTheDocument();
    });

    it("saving sends the photo so it becomes the food's picture", async () => {
      const { server, user } = await openNewFood({
        "POST /api/photos/analyze": () => ({ photoIds: ["p-1"], draft: labelDraft, errors: [], labelReading: true }),
        "POST /api/my-foods": (b) => ({ food: { ...shake, id: 99, name: b.name } }),
      });
      await user.upload(screen.getByLabelText("Photo file"), photo());
      await screen.findByDisplayValue("Protein Bar");
      await user.click(screen.getByRole("button", { name: "Save food" }));
      await waitFor(() => expect(server.sent.some((s) => s.method === "POST" && s.path === "/api/my-foods")).toBe(true));
      expect(server.sent.find((s) => s.method === "POST" && s.path === "/api/my-foods")!.body).toMatchObject({ name: "Protein Bar", photoId: "p-1" });
    });

    it("editing a food has no Photo button", async () => {
      show({ "GET /api/my-foods/:id": () => ({ food: chiliDetail }) });
      const user = userEvent.setup();
      await user.click(within(await screen.findByRole("list", { name: "My foods" })).getByRole("button", { name: /^Peanut protein shake/ }));
      expect(screen.getByRole("heading", { level: 1, name: "Edit food" })).toBeInTheDocument();
      expect(screen.queryByRole("button", { name: "Photo" })).not.toBeInTheDocument();
    });
  });

  it("tapping a recipe opens it in the recipe editor; a plain food in the food form", async () => {
    show({ "GET /api/my-foods/:id": () => ({ food: chiliDetail }) });
    const user = userEvent.setup();
    const list = await screen.findByRole("list", { name: "My foods" });
    await user.click(within(list).getByRole("button", { name: /^Chili/ }));
    expect(screen.getByRole("heading", { level: 1, name: "Edit recipe" })).toBeInTheDocument();
    expect(await screen.findByRole("textbox", { name: "Name" })).toHaveValue("Chili");
    await user.click(screen.getByRole("button", { name: "‹ My Foods" }));
    await user.click(within(await screen.findByRole("list", { name: "My foods" })).getByRole("button", { name: /^Peanut protein shake/ }));
    expect(screen.getByRole("heading", { level: 1, name: "Edit food" })).toBeInTheDocument();
    expect(screen.getByRole("textbox", { name: "Name" })).toHaveValue("Peanut protein shake");
  });

  it("delete: a food never logged is removed; one that's in use is hidden", async () => {
    let foods = [chili, breakfastMeal, shake];
    const server = show({
      "GET /api/my-foods": () => ({ foods }),
      "DELETE /api/my-foods/:id": (_b, path) => {
        foods = foods.filter((f) => !path.endsWith(`/${f.id}`));
        // The server's answer: { archived: false } when deleted, { archived: true } when hidden
        return { archived: !path.endsWith("/5") };
      },
    });
    const user = userEvent.setup();
    let list = await screen.findByRole("list", { name: "My foods" });
    await user.click(within(list).getByRole("button", { name: "Delete Peanut protein shake" }));
    const confirm = screen.getByRole("alertdialog", { name: "Delete Peanut protein shake?" });
    await user.click(within(confirm).getByRole("button", { name: "Delete" }));
    expect(await screen.findByRole("status")).toHaveTextContent("Removed");
    expect(server.writes().map((w) => `${w.method} ${w.path}`)).toEqual(["DELETE /api/my-foods/5"]);
    list = screen.getByRole("list", { name: "My foods" });
    await waitFor(() => expect(within(list).queryByRole("button", { name: /^Peanut protein shake/ })).toBeNull());

    await user.click(within(list).getByRole("button", { name: "Delete Chili" }));
    await user.click(within(screen.getByRole("alertdialog")).getByRole("button", { name: "Delete" }));
    await waitFor(() => expect(screen.getByRole("status")).toHaveTextContent("Hidden (it's in use)"));
    await waitFor(() => expect(within(list).queryByRole("button", { name: /^Chili/ })).toBeNull());
  });

  it("Back returns where you came from: the Dashboard by default (there is no Log page)", async () => {
    show();
    expect(screen.getByRole("link", { name: "‹ Back" })).toHaveAttribute("href", "#/");
  });

  it("Back returns to the Dashboard when My Foods was opened from there", async () => {
    window.location.hash = "#/log/my-foods?from=/";
    show();
    expect(screen.getByRole("link", { name: "‹ Back" })).toHaveAttribute("href", "#/");
  });
});
