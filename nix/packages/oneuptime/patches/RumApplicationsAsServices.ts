import RumApplication from "Common/Models/DatabaseModels/RumApplication";
import Service from "Common/Models/DatabaseModels/Service";
import RecordsById from "Common/UI/Utils/RecordsById";
import Select from "Common/Types/BaseDatabase/Select";

/*
 * The RUM applications among `ids`, as the services the exceptions views draw.
 * A failed read leaves them out: their rows keep the fallback label.
 */
export const readRumApplicationsAsServices: (
  ids: Array<string>,
) => Promise<Array<Service>> = async (
  ids: Array<string>,
): Promise<Array<Service>> => {
  try {
    const applications: Array<RumApplication> =
      await RecordsById.read<RumApplication>({
        modelType: RumApplication,
        ids: ids.filter(Boolean),
        select: { _id: true, name: true },
      });

    return applications.map((application: RumApplication): Service => {
      const service: Service = new Service();
      service.id = application.id!;
      service.name = application.name || "";
      return service;
    });
  } catch {
    return [];
  }
};

// RecordsById.read for services, with the RUM applications among the ids added.
export const readServicesAndRumApplications: (data: {
  modelType: { new (): Service };
  ids: Array<string>;
  select: Select<Service>;
}) => Promise<Array<Service>> = async (data: {
  modelType: { new (): Service };
  ids: Array<string>;
  select: Select<Service>;
}): Promise<Array<Service>> => {
  const applications: Array<Service> = await readRumApplicationsAsServices(
    data.ids,
  );

  return applications.concat(await RecordsById.read<Service>(data));
};
