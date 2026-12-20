# Running on a real fleet

Start with [Getting started](../README.md#getting-started), then switch from simulation to
deploying with Argo CD. You also need an Argo CD 3.4 or later, in the `argocd` namespace, that
Kargo can reach and that has every fleet cluster registered under its folder name in the
inventory (`prd-aws-na-us-virginia-003`). Version 3.4 is the first to support `Delete=confirm`
on an Application, which the ApplicationSets use (see
[Deletion](../setup/argocd/applicationsets/README.md#deletion)).

1. **[Fork both repositories](../README.md#forking)**, if you haven't already, and list your
   own clusters in the inventory.
2. **Apply the Argo CD resources**, the AppProject first:

   ```sh
   kubectl apply -f setup/argocd/appproject.yaml
   kubectl apply -f setup/argocd/applicationsets/
   ```

   The ApplicationSets create one Application per cluster and addon, without syncing them.
   Each one stays OutOfSync until Kargo first promotes to it.
3. **Switch the Stages to the real promote task**, then apply the Kargo resources and commit
   the change to your fork:

   ```sh
   sed -i.bak 's/name: promote-sim$/name: promote/' setup/kargo/stages/*.yaml
   rm setup/kargo/stages/*.bak
   kargo apply -R -f setup/kargo/
   ```

   The Stages then run `promote`, which updates each cluster's Argo CD Application.
4. **Promote each addon's current Freight through every wave once.** Nothing is deployed
   until then. Argo CD syncs an Application only when Kargo promotes to it, or when you sync
   it by hand, so a merge to `main` reaches clusters only when it's promoted. The [Walkthrough](walkthrough.md) shows the commands. Freight the
   simulation already promoted still has to be promoted again: the simulation changed nothing.
