import { accounts } from "@/data/accounts";

const QUEUE = "/";

/** Where a person starts who asked for no page: an owner with the state of the company, everybody else with the work. */
export const landingPage = (): Promise<string> =>
  accounts.session().then(
    ({ person }) => (person.access === "OWNER" ? "/overview" : QUEUE),
    () => QUEUE,
  );
