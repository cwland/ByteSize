import { afterEach, describe, expect, it, vi } from "vitest";
import { screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import GoalsPage from "./GoalsPage";
import { planPickerHref } from "../../plans";
import { fakeServer } from "../../test/fakeServer";
import { renderWithSession } from "../../test/renderWithSession";
import { bodyA, m3Routes, plansA, noNutrientRanges, nutrientRanges, steadyTargets } from "../../test/fixtures";
import { glp1View } from "../../test/glp1Fixtures";
import { weightJson } from "../../test/weightFixtures";

describe("Goals", () => {
  afterEach(() => void vi.useRealTimers());

  it("Goals shows targets and saves edits", async () => {
    const server = fakeServer({
      ...m3Routes,
      "GET /api/targets": () => ({ targets: steadyTargets }),
      "PUT /api/targets": (b) => ({ targets: { ...b, plan: null, effectiveFrom: "2026-11-16" } }),
    });
    renderWithSession(<GoalsPage />);
    expect(await screen.findByText("Steady plan")).toBeInTheDocument();
    expect(screen.getByText("1,810–2,110 cals")).toBeInTheDocument();
    expect(screen.getByText("126–180 g")).toBeInTheDocument();
    expect(screen.getByText("25–38 g")).toBeInTheDocument();
    expect(screen.getByText("64–128 fl oz")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Change plan" })).toBeInTheDocument();
    // §40b: how workout calories count sits in Your plan
    const plan = screen.getByRole("region", { name: "Plan" });
    expect(await within(plan).findByRole("group", { name: "Workout calories" })).toHaveTextContent("Just show them");

    const user = userEvent.setup();
    await user.click(screen.getByRole("button", { name: "Edit targets" }));
    const max = screen.getByLabelText("Calories max");
    expect(max).toHaveValue(2110);
    await user.clear(max);
    await user.type(max, "2000");
    await user.clear(screen.getByLabelText("Water min (fl oz)"));
    await user.type(screen.getByLabelText("Water min (fl oz)"), "80");
    await user.click(screen.getByRole("button", { name: "Save targets" }));

    const put = server.writes().find((w) => w.method === "PUT" && w.path === "/api/targets")!;
    expect(put.body).toEqual({
      calories: { min: 1810, max: 2000 },
      protein_g: { min: 126, max: 180 },
      fiber_g: { min: 25, max: 38 },
      water_ml: { min: 2366, max: 3785 },
    });
    expect(await screen.findByText("Your own targets")).toBeInTheDocument();
    expect(screen.getByText("1,810–2,000 cals")).toBeInTheDocument();
  });

  it("shows and edits the nutrient targets: limits only have a max, with the USDA guideline to go back to", async () => {
    const server = fakeServer({
      ...m3Routes,
      "GET /api/targets": () => ({ targets: { ...steadyTargets, ...nutrientRanges, sodium_mg: { min: 0, max: 1500 } } }),
      "PUT /api/targets": (b) => ({ targets: { ...b, plan: null, effectiveFrom: "2026-11-16" } }),
    });
    renderWithSession(<GoalsPage />);
    const plan = await screen.findByRole("region", { name: "Plan" });
    for (const text of ["127–226 g", "54–79 g", "under 23 g", "under 51 g", "under 1,500 mg"]) expect(within(plan).getByText(text)).toBeInTheDocument();

    const user = userEvent.setup();
    await user.click(screen.getByRole("button", { name: "Edit targets" }));
    expect(screen.queryByLabelText("Sodium min (mg)")).toBeNull();
    expect(screen.getByLabelText("Sodium max (mg)")).toHaveValue(1500);
    expect(screen.getByText("USDA: under 2,300 mg")).toBeInTheDocument();
    await user.click(screen.getByRole("button", { name: "Use guideline for sodium" }));
    expect(screen.getByLabelText("Sodium max (mg)")).toHaveValue(2300);
    // The guideline follows the calories being typed
    await user.clear(screen.getByLabelText("Calories max"));
    await user.type(screen.getByLabelText("Calories max"), "2000");
    expect(screen.getByText("USDA: under 10% of calories (about 50 g)")).toBeInTheDocument();
    await user.click(screen.getByRole("button", { name: "Use guideline for added sugar" }));
    await user.clear(screen.getByLabelText("Carbs min (g)"));
    await user.type(screen.getByLabelText("Carbs min (g)"), "0"); // 0 is a fine low end for carbs
    await user.click(screen.getByRole("button", { name: "Save targets" }));
    const put = server.writes().find((w) => w.method === "PUT" && w.path === "/api/targets")!;
    expect(put.body).toMatchObject({ ...nutrientRanges, carbs_g: { min: 0, max: 226 }, added_sugar_g: { min: 0, max: 50 } });
  });

  it("a plan from before nutrient targets doesn't list them; left blank they aren't sent; half a range is an error", async () => {
    const server = fakeServer({
      ...m3Routes,
      "GET /api/targets": () => ({ targets: { ...steadyTargets, ...noNutrientRanges } }),
      "PUT /api/targets": (b) => ({ targets: { ...b, ...nutrientRanges, plan: null, effectiveFrom: "2026-11-16" } }),
    });
    renderWithSession(<GoalsPage />);
    const plan = await screen.findByRole("region", { name: "Plan" });
    expect(within(plan).queryByText("Sodium")).toBeNull();
    const user = userEvent.setup();
    await user.click(screen.getByRole("button", { name: "Edit targets" }));
    await user.type(screen.getByLabelText("Fat max (g)"), "70");
    await user.click(screen.getByRole("button", { name: "Save targets" }));
    expect(screen.getByText("Enter a min and max for fat")).toBeInTheDocument();
    expect(server.writes()).toEqual([]);
    await user.clear(screen.getByLabelText("Fat max (g)"));
    await user.click(screen.getByRole("button", { name: "Save targets" }));
    expect(Object.keys(server.writes()[0].body as object)).toEqual(["calories", "protein_g", "fiber_g", "water_ml"]);
  });

  it("a carbs target of 0-0 (protein takes all the calories) doesn't stop the others being saved", async () => {
    const server = fakeServer({
      ...m3Routes,
      "GET /api/targets": () => ({ targets: { ...steadyTargets, ...nutrientRanges, carbs_g: { min: 0, max: 0 } } }),
      "PUT /api/targets": (b) => ({ targets: { ...b, plan: null, effectiveFrom: "2026-11-16" } }),
    });
    renderWithSession(<GoalsPage />);
    const user = userEvent.setup();
    await user.click(await screen.findByRole("button", { name: "Edit targets" }));
    await user.click(screen.getByRole("button", { name: "Save targets" }));
    expect(server.writes()[0].body).toMatchObject({ carbs_g: { min: 0, max: 0 } });
  });

  it("asks for today's targets in the person's time zone", async () => {
    const server = fakeServer({ ...m3Routes, "GET /api/targets": () => ({ targets: null }) });
    renderWithSession(<GoalsPage />);
    expect(await screen.findByRole("button", { name: "Pick a plan" })).toBeInTheDocument();
    expect(server.sent.find((s) => s.path.startsWith("/api/targets"))!.path).toMatch(/^\/api\/targets\?day=\d{4}-\d{2}-\d{2}$/);
  });

  it("Goals has Edit my details", async () => {
    const server = fakeServer({
      ...m3Routes,
      "GET /api/targets": () => ({ targets: steadyTargets }),
      "GET /api/body": () => ({ body: bodyA }),
      "PUT /api/body": (b) => ({ body: { ...b, needsReview: false } }),
      "GET /api/plans": () => plansA,
    });
    renderWithSession(<GoalsPage />);
    const user = userEvent.setup();
    await user.click(await screen.findByRole("button", { name: "Edit my details" }));
    expect(await screen.findByRole("heading", { name: "Tell us about yourself" })).toBeInTheDocument();
    expect(screen.getByLabelText("Birthdate")).toHaveValue("1974-06-01");
    expect(screen.getByRole("radio", { name: /On your feet some of the day/ })).toHaveAttribute("aria-checked", "true");
    await user.click(screen.getByRole("button", { name: "See my plans" }));
    expect(await screen.findByRole("heading", { name: "Choose your plan" })).toBeInTheDocument();
    expect(server.writes().find((w) => w.path === "/api/body")!.body).toMatchObject({ birthDate: "1974-06-01", activity: "some" });
    await user.click(screen.getByRole("button", { name: "Cancel" }));
    expect(await screen.findByText("Steady plan")).toBeInTheDocument();
  });

  it("shows the weight section, whose re-plan hint opens the plan picker", async () => {
    fakeServer({
      ...m3Routes,
      "GET /api/targets": () => ({ targets: steadyTargets }),
      "GET /api/weight": () => weightJson({ replanHint: true }),
      "GET /api/body": () => ({ body: bodyA }),
      "GET /api/plans": () => plansA,
    });
    renderWithSession(<GoalsPage />);
    expect(await screen.findByText("Your weight has changed — check your plan")).toBeInTheDocument();
    await userEvent.setup().click(screen.getByRole("button", { name: "Check your plan" }));
    expect(await screen.findByRole("heading", { name: "Choose your plan" })).toBeInTheDocument();
  });

  it("Goals shows weekly trends and badges; vacation mode and the GLP-1 shots button have gone", async () => {
    fakeServer({
      ...m3Routes,
      "GET /api/targets": () => ({ targets: steadyTargets }),
      "GET /api/trends/weekly": () => ({ weeks: [] }),
      "GET /api/badges": () => ({ badges: [{ id: "first_weigh_in", earnedOn: null, seen: false }], new: [] }),
    });
    renderWithSession(<GoalsPage />);
    expect(await screen.findByRole("region", { name: "Weekly trends" })).toBeInTheDocument();
    expect(await screen.findByRole("listitem", { name: "First weigh-in" })).toBeInTheDocument();
    expect(screen.queryByRole("region", { name: "Vacation mode" })).not.toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "GLP-1 shots" })).not.toBeInTheDocument();
  });

  it("marks each dose on the weight chart, the starting dose included, and says so in the chart's summary", async () => {
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(new Date("2026-11-17T20:00:00Z"));
    fakeServer({
      ...m3Routes,
      "GET /api/targets": () => ({ targets: steadyTargets }),
      "GET /api/weight": () => weightJson(),
      "GET /api/glp1": () => glp1View(), // 0.5 mg from Nov 6, 1 mg from Nov 13
    });
    renderWithSession(<GoalsPage />);
    const weight = await screen.findByRole("region", { name: "Weight" });
    await vi.waitFor(() => expect(within(weight).getAllByTestId("marker")).toHaveLength(2));
    expect(within(weight).getAllByTestId("marker").map((m) => m.textContent)).toEqual(["0.5 mg", "1 mg"]);
    expect(within(weight).getByRole("img").getAttribute("aria-label")).toMatch(/dose 0\.5 mg from Nov 6, dose 1 mg from Nov 13$/);
  });

  it("no GLP-1 set up (or /api/glp1 failing): no markers, nothing else breaks", async () => {
    // The weight fixture's weigh-ins are dated Nov 2026; pin the clock so they stay inside the chart's window
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(new Date("2026-11-17T20:00:00Z"));
    fakeServer({ ...m3Routes, "GET /api/targets": () => ({ targets: steadyTargets }), "GET /api/weight": () => weightJson(), "GET /api/glp1": () => ({ status: 500, json: { error: "Down" } }) });
    renderWithSession(<GoalsPage />);
    const weight = await screen.findByRole("region", { name: "Weight" });
    expect(await within(weight).findByRole("img")).toBeInTheDocument();
    expect(within(weight).queryByTestId("marker")).not.toBeInTheDocument();
    expect(screen.queryByRole("alert")).not.toBeInTheDocument();
  });

  it("orders Goals by default: plan, goal date, badges (left), then weight, weekly trends (right); no error notices by default", async () => {
    fakeServer({ ...m3Routes, "GET /api/targets": () => ({ targets: steadyTargets }) });
    renderWithSession(<GoalsPage />);
    await screen.findByText("Steady plan");
    await screen.findByRole("region", { name: "Badges" });
    const order = ["Plan", "Goal date", "Badges", "Weight", "Weekly trends"].map((name) => screen.getByRole("region", { name }));
    for (let i = 1; i < order.length; i++) expect(order[i - 1].compareDocumentPosition(order[i]) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(screen.queryByRole("alert")).not.toBeInTheDocument();
  });

  it("one estimate and one weight request: the Weight card's line and the Goal date agree", async () => {
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(new Date("2026-11-17T20:00:00Z"));
    const server = fakeServer({ ...m3Routes, "GET /api/targets": () => ({ targets: steadyTargets }), "GET /api/weight": () => weightJson() });
    renderWithSession(<GoalsPage />);
    const weight = await screen.findByRole("region", { name: "Weight" });
    expect(await within(weight).findByText("Losing 1.2 lb a week — goal around Jun 29, 2027")).toBeInTheDocument();
    expect(await within(screen.getByRole("region", { name: "Goal date" })).findByText(/At your pace:/)).toHaveTextContent("around Jun 29, 2027");
    expect(server.sent.filter((x) => x.path.startsWith("/api/weight"))).toHaveLength(1);
  });

  it("shows the person's saved Goals layout", async () => {
    const server = fakeServer({
      ...m3Routes,
      "GET /api/targets": () => ({ targets: steadyTargets }),
      "GET /api/layouts/goals": () => ({ layout: { version: 1, columns: [["badges"], ["goal-date"], []] } }),
    });
    renderWithSession(<GoalsPage />);
    const goalDate = await screen.findByRole("region", { name: "Goal date" });
    const badges = screen.getByRole("region", { name: "Badges" });
    expect(badges.compareDocumentPosition(goalDate) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(screen.queryByRole("region", { name: "Plan" })).not.toBeInTheDocument();
    expect(server.sent.some((s) => s.path === "/api/layouts/goals")).toBe(true);
  });

  it("Edit page: move, remove and add widgets back, then Save stores the Goals layout", async () => {
    const server = fakeServer({
      ...m3Routes,
      "GET /api/targets": () => ({ targets: steadyTargets }),
      "PUT /api/layouts/goals": (b) => ({ layout: b }),
    });
    renderWithSession(<GoalsPage />);
    const user = userEvent.setup();
    await screen.findByText("Steady plan");
    await waitFor(() => expect(screen.getByRole("button", { name: "Edit page" })).toBeEnabled());
    await user.click(screen.getByRole("button", { name: "Edit page" }));
    // Widgets are cards while editing (they don't load or work)
    expect(screen.queryByText("Steady plan")).not.toBeInTheDocument();
    expect(screen.getAllByRole("group").map((g) => g.getAttribute("aria-label"))).toEqual(["Your plan", "Goal date", "Goals", "Badges", "Weight", "Activity", "Weekly trends", "Past goals"]);
    await user.click(screen.getByRole("button", { name: "Move Goal date up" }));
    await user.click(screen.getByRole("button", { name: "Remove Badges" }));
    await user.click(screen.getByRole("button", { name: "Add widget" }));
    const list = screen.getByRole("dialog", { name: "Add widget" });
    // Only Goals widgets are offered here
    expect(within(list).getAllByRole("button", { name: /^Add / }).map((b) => b.getAttribute("aria-label"))).toEqual(["Add Insights", "Add Badges"]); // Insights (§43) is offered on Goals too
    await user.click(within(list).getByRole("button", { name: "Add Badges" }));
    await user.click(screen.getByRole("button", { name: "Add widget" }));
    // Insights isn't on Goals by default: still offered
    expect(within(screen.getByRole("dialog", { name: "Add widget" })).getAllByRole("button", { name: /^Add / }).map((b) => b.getAttribute("aria-label"))).toEqual(["Add Insights"]);
    await user.click(within(screen.getByRole("dialog", { name: "Add widget" })).getByRole("button", { name: "Close" }));
    await user.click(screen.getByRole("button", { name: "Save" }));
    expect(server.writes()).toEqual([expect.objectContaining({ method: "PUT", path: "/api/layouts/goals", body: { version: 1, columns: [["goal-date", "your-plan", "goals"], ["weight-chart", "activity", "weekly-trends", "past-goals"], ["badges"]] } })]); // added to the shortest column
    expect(await screen.findByText("Steady plan")).toBeInTheDocument();
    expect(screen.getByRole("region", { name: "Goal date" }).compareDocumentPosition(screen.getByRole("region", { name: "Plan" })) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
  });

  it("the plan picker opened from the Dashboard (#/goals/plan?from=/) goes back there on Cancel; from Goals it stays", async () => {
    fakeServer({ ...m3Routes, "GET /api/targets": () => ({ targets: steadyTargets }), "GET /api/body": () => ({ body: bodyA }), "GET /api/plans": () => plansA });
    window.location.hash = "#/goals/plan?from=/";
    const user = userEvent.setup();
    const { unmount } = renderWithSession(<GoalsPage />);
    expect(await screen.findByRole("heading", { name: "Choose your plan" })).toBeInTheDocument();
    await user.click(screen.getByRole("button", { name: "Cancel" }));
    expect(window.location.hash).toBe("#/");
    unmount();
    window.location.hash = "#/goals/plan";
    renderWithSession(<GoalsPage />);
    await user.click(await screen.findByRole("button", { name: "Cancel" }));
    expect(window.location.hash).toBe("#/goals");
    window.location.hash = "";
  });

  it("an encoded from comes back whole, its own ? and & included (§46)", async () => {
    fakeServer({ ...m3Routes, "GET /api/targets": () => ({ targets: steadyTargets }), "GET /api/body": () => ({ body: bodyA }), "GET /api/plans": () => plansA });
    window.location.hash = planPickerHref("/log/my-foods?from=/glp1&x=1");
    renderWithSession(<GoalsPage />);
    await userEvent.setup().click(await screen.findByRole("button", { name: "Cancel" }));
    expect(window.location.hash).toBe("#/log/my-foods?from=/glp1&x=1");
    window.location.hash = "";
  });

  it("#/goals/details, and the goal date's Set a goal weight link, open Edit my details", async () => {
    fakeServer({
      ...m3Routes,
      "GET /api/targets": () => ({ targets: steadyTargets }),
      "GET /api/weight": () => weightJson({ goalKg: null, goalDate: { status: "no_goal" } }),
      "GET /api/body": () => ({ body: bodyA }),
      "GET /api/plans": () => plansA,
    });
    window.location.hash = "#/goals";
    renderWithSession(<GoalsPage />);
    const link = await within(await screen.findByRole("region", { name: "Goal date" })).findByRole("link", { name: "Set a goal weight" });
    await userEvent.setup().click(link);
    expect(await screen.findByRole("heading", { name: "Tell us about yourself" })).toBeInTheDocument();
    window.location.hash = "";
  });

  it("when weekly trends fail to load, the other sections still render", async () => {
    fakeServer({
      ...m3Routes,
      "GET /api/targets": () => ({ targets: steadyTargets }),
      "GET /api/weight": () => weightJson(),
      "GET /api/trends/weekly": () => ({ status: 500, json: { error: "Trends are down" } }),
      "GET /api/badges": () => ({ badges: [{ id: "first_weigh_in", earnedOn: "2026-10-20", seen: true }], new: [] }),
    });
    renderWithSession(<GoalsPage />);
    const trends = await screen.findByRole("region", { name: "Weekly trends" });
    expect(await within(trends).findByRole("alert")).toHaveTextContent("Trends are down");
    expect(screen.getByText("Steady plan")).toBeInTheDocument();
    expect(await screen.findByTestId("weight-now")).toHaveTextContent("221.4 lb");
    expect(await screen.findByRole("listitem", { name: "First weigh-in" })).toBeInTheDocument();
    expect(screen.getAllByRole("alert")).toHaveLength(1);
  });
});
